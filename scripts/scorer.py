"""Train and replay the compact ArabicScorer model using local files only."""
import argparse
import json
import platform
import re
import struct
import zlib
from collections import Counter, defaultdict
from functools import lru_cache
from hashlib import sha256
from pathlib import Path

LETTERS = "ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة"
VOWELS = "ًٌٍَُِْ"
SHADDA, DAGGER = "ّ", "ٰ"
MARKS = VOWELS + SHADDA + DAGGER
BOUNDARY = re.compile(f"[^{LETTERS}{MARKS} \\t]+")
MAGIC = b"TKSCOR01"
MAX_BYTES = 8 * 1024 * 1024
INDEX = struct.Struct("<QI")
ROW = struct.Struct("<HBB")
HEADER = struct.Struct("<8sII")


def label(marks):
    return (8 if SHADDA in marks else 0) + next((VOWELS.index(c) + 1 for c in marks if c in VOWELS), 0)


def marks(code):
    return SHADDA * (code >> 3) + (VOWELS[(code & 7) - 1] if code & 7 else "")


@lru_cache(maxsize=131072)
def parse(token):
    letters, clusters = [], []
    for c in token:
        if c in LETTERS:
            letters.append(c)
            clusters.append("")
        elif c in MARKS and clusters and c not in clusters[-1]:
            if c in VOWELS and any(v in VOWELS for v in clusters[-1]):
                return None
            clusters[-1] += c
        else:
            return None
    if not 1 <= len(letters) <= 32:
        return None
    labels = bytes(map(label, clusters))
    if 15 in labels:  # shadda and sukun
        return None
    return "".join(letters), labels, tuple(clusters)


def partition(bare):
    return "reserved" if int.from_bytes(sha256(bare.encode()).digest()[:4], "little") % 20 == 0 else "fit"


def segments(path, stats, *, fit=False):
    seen = set()
    with path.open(encoding="utf-8-sig") as source:
        for line in source:
            stats["lines"] += 1
            bare = " ".join("".join(c for c in line if c not in MARKS).split())
            fingerprint = sha256(bare.encode()).digest()
            if fingerprint in seen:
                stats["duplicate_lines"] += 1
                continue
            seen.add(fingerprint)
            if fit and partition(bare) == "reserved":
                stats["reserved_lines"] += 1
                continue
            for part in BOUNDARY.split(line):
                row = []
                for token in part.split():
                    parsed = parse(token)
                    if parsed is None:
                        stats["invalid_tokens"] += 1
                        if row:
                            yield row
                            row = []
                    else:
                        row.append(parsed[:2])
                if row:
                    yield row


# FNV-1a over domain-separated UTF-8 features. Never use a hash to reconstruct text.
def key(feature):
    value = 14695981039346656037
    for b in feature:
        value = (value ^ b) * 1099511628211 & 0xffffffffffffffff
    return value


def neighbor(side, word, other, vowel=0):
    return side + word.encode() + b"\0" + other.encode() + bytes([vowel])


def transition(word, i, previous):
    window = ("^^" + word + "$$")[i:i + 5]
    return b"C" + window.encode() + bytes([previous])


def grams(row):
    words = [w for w, _ in row]
    return zip(*(words[i:] for i in range(5)))


def train(path, diagnostic=None):
    stats = Counter()
    diagnostic = diagnostic or []
    held = {tuple(w for w, _ in row) for row in diagnostic}
    windows = {g for row in diagnostic for g in grams(row)}
    common, exact = set(), set()
    lexicon = defaultdict(Counter)
    pairs = Counter()
    # Count bare pairs before allocating conditional reading histograms.
    for row in segments(path, stats, fit=True):
        words = tuple(w for w, _ in row)
        if words in held:
            exact.add(words)
        common.update(g for g in grams(row) if g in windows)
        pairs.update(zip(words, words[1:]))
        for word, reading in row:
            lexicon[word][reading] += 1
            stats["fit_words"] += 1
            stats["marked_words"] += int(any(reading))
    if not stats["marked_words"]:
        raise ValueError("No vocalized Arabic training words")
    stats["diagnostic_exact_segments"] = sum(tuple(w for w, _ in r) in exact for r in diagnostic)
    stats["diagnostic_shared_fivegrams"] = len(common)
    stats["diagnostic_segments_with_shared_fivegram"] = sum(
        any(g in common for g in grams(r)) for r in diagnostic)
    frequent = {pair for pair, count in pairs.items() if count >= 5}
    del pairs
    model = {}

    def add(feature, counts, minimum):
        total = sum(counts.values())
        if total < minimum:
            return
        top = sorted(counts.items(), key=lambda item: (-item[1], item[0]))[:8]
        readings = [(255 * count / total, reading) for reading, count in top if count * 255 >= total]
        if not readings:
            return
        k = key(feature)
        if k in model:
            raise ValueError("Feature collision")
        model[k] = min(total, 65535), readings
        stats["rows_" + chr(feature[0])] += 1

    transitions = defaultdict(Counter)
    for word, counts in lexicon.items():
        add(b"W" + word.encode(), counts, 8)
        for reading, count in counts.items():
            for i, code in enumerate(reading[:-1]):
                transitions[transition(word, i, reading[i-1] if i else 0)][bytes([code])] += count
    del lexicon
    for feature, counts in transitions.items():
        add(feature, counts, 32)
    del transitions

    context = defaultdict(Counter)
    for row in segments(path, Counter(), fit=True):
        for (left, prior), (right, current) in zip(row, row[1:]):
            if (left, right) in frequent:
                context[neighbor(b"L", right, left)][current] += 1
                context[neighbor(b"R", left, right)][prior] += 1
                if prior[0] & 7:
                    context[neighbor(b"T", right, left, prior[0] & 7)][current] += 1
    for feature, counts in context.items():
        add(feature, counts, 5)
    if not model:
        raise ValueError("No supported readings above training thresholds")
    return model, stats


def compact(model, budget):
    """Keep complete rows in descending support order. Do not trim individual readings."""
    if not HEADER.size < budget <= MAX_BYTES:
        raise ValueError("Invalid scorer budget")
    remaining = budget - HEADER.size
    chosen = {}
    for key in sorted(model, key=lambda k: (-model[k][0], k)):
        support, readings = model[key]
        size = INDEX.size + ROW.size + sum(1 + len(seq) for _, seq in readings)
        if size <= remaining:
            chosen[key] = support, readings
            remaining -= size
    if not chosen:
        raise ValueError("Budget excludes every reading")
    return chosen


def encode(model):
    index, payload = bytearray(), bytearray()
    for k, (support, readings) in sorted(model.items()):
        index.extend(INDEX.pack(k, len(payload)))
        payload.extend(ROW.pack(support, len(readings[0][1]), len(readings)))
        for weight, reading in readings:
            payload.append(int(weight))
            payload.extend(reading)
    body = index + payload
    if HEADER.size + len(body) > MAX_BYTES:
        raise ValueError("Scorer exceeds the 8 MiB resource limit")
    return HEADER.pack(MAGIC, len(model), zlib.crc32(body)) + body


def decode(data):
    if not HEADER.size <= len(data) <= MAX_BYTES:
        raise ValueError("Bad model length")
    magic, count, crc = HEADER.unpack_from(data)
    body = data[HEADER.size:]
    if magic != MAGIC or not 0 < count <= len(body) // 18 or zlib.crc32(body) != crc:
        raise ValueError("Bad scorer header or checksum")
    start = pos = INDEX.size * count
    model = {}
    last = -1
    for i in range(count):
        k, offset = INDEX.unpack_from(body, i * INDEX.size)
        if k <= last or offset != pos - start or pos + ROW.size > len(body):
            raise ValueError("Bad scorer index")
        last = k
        support, length, size = ROW.unpack_from(body, pos)
        pos += ROW.size
        if not support or not 1 <= length <= 32 or not 1 <= size <= 8 or pos + size*(length+1) > len(body):
            raise ValueError("Bad scorer row")
        readings = []
        for _ in range(size):
            weight, reading = body[pos], body[pos+1:pos+length+1]
            if not weight or max(reading) >= 15:
                raise ValueError("Bad scorer labels")
            readings.append((weight, reading))
            pos += length + 1
        if sum(w for w, _ in readings) > 255:
            raise ValueError("Bad scorer weights")
        model[k] = support, readings
    if pos != len(body):
        raise ValueError("Trailing model bytes")
    return model


def compatible(typed, code):
    return (not typed & 8 or code & 8) and (not typed & 7 or typed & 7 == code & 7)


def votes(row, typed, minimum, confidence):
    if not row or len(row[1][0][1]) != len(typed):
        return {}
    support, readings = row
    mass = 255
    hist = [Counter() for _ in typed]
    for weight, reading in readings:
        if all(compatible(t, c) for t, c in zip(typed, reading)):
            for h, code in zip(hist, reading):
                h[code] += weight
        else:
            mass -= weight
    # Unknown tail probability remains in the denominator after filtering.
    if mass * support < minimum * 255:
        return {}
    result = {}
    for i, h in enumerate(hist):
        for code, weight in h.items():
            if weight * 100 >= confidence * mass:
                result[i] = code
    return result


def merge(typed, original, code):
    if DAGGER in typed + original:
        return typed or original
    if code is None:
        if not typed:
            return original
        code = label(original)
        if code & 7 and label(typed) & 7 and code & 7 != label(typed) & 7:
            return typed
        code |= label(typed)
        if code == 15:
            return typed
    return typed + "".join(c for c in marks(code) if c not in typed)


def predict(model, words, baseline, left_only, *, lexical=True, context=True, chars=True):
    if len(words) != len(baseline):
        return words[:]
    parsed = [parse(w) for w in words]
    outputs = []
    for j, item in enumerate(parsed):
        base = parse(baseline[j])
        if not item or not base or item[0] != base[0]:
            outputs.append(words[j])
            continue
        word, typed, raw = item
        strong, left, right, prior = {}, {}, {}, {}
        if lexical:
            prior = votes(model.get(key(b"W" + word.encode())), typed, 8, 90)
        if context and j and parsed[j-1]:
            prev, codes, _ = parsed[j-1]
            left = votes(model.get(key(neighbor(b"L", word, prev))), typed, 5, 82)
            if codes[0] & 7:
                strong = votes(model.get(key(neighbor(b"T", word, prev, codes[0] & 7))), typed, 5, 82)
        if context and not left_only and j+1 < len(words) and parsed[j+1]:
            right = votes(model.get(key(neighbor(b"R", word, parsed[j+1][0]))), typed, 5, 82)
        result, previous = [], 0
        for i, c in enumerate(word):
            code = strong.get(i, left.get(i, right.get(i, prior.get(i))))
            if i not in strong and i in left and i in right and left[i] != right[i]:
                code = None
            elif code is None and chars and i < len(word)-1:
                row = model.get(key(transition(word, i, previous)))
                code = votes(row, typed[i:i+1], 32, 98).get(0)
            cluster = merge(raw[i], base[2][i], code)
            result.append(c + cluster)
            previous = label(cluster)
        outputs.append("".join(result))
    return outputs


def measure(totals, gold, output, baseline):
    for (word, truth), predicted, original in zip(gold, output, baseline, strict=True):
        parsed = parse(predicted)
        if not parsed or parsed[0] != word:
            raise ValueError("Prediction changed base letters or emitted invalid marks")
        actual = parsed[1]
        totals["words"] += 1
        totals["letters"] += len(word)
        totals["word_errors"] += int(actual != truth)
        totals["internal_word_errors"] += int(actual[:-1] != truth[:-1])
        totals["ending_errors"] += int(actual[-1] != truth[-1])
        totals["required_endings"] += int(bool(truth[-1]))
        totals["required_ending_errors"] += int(bool(truth[-1]) and actual[-1] != truth[-1])
        totals["false_ending_marks"] += int(not truth[-1] and bool(actual[-1]))
        totals["correct_final_kasra"] += int(actual[-1] & 7 == truth[-1] & 7 == 6)
        totals["excess_final_kasra"] += int(actual[-1] & 7 == 6 and truth[-1] & 7 != 6)
        for a, b, t in zip(actual, parse(original)[1], truth, strict=True):
            totals["letter_errors"] += int(a != t)
            totals["required_marks"] += int(bool(t))
            totals["required_mark_errors"] += int(bool(t) and a != t)
            totals["fixed_letters"] += int(b != t and a == t)
            totals["regressed_letters"] += int(b == t and a != t)


def benchmark(rows, source, quantized, shape):
    results = defaultdict(Counter)
    if not rows or not any(any(reading) for row in rows for _, reading in row):
        raise ValueError("Diagnostic requires vocalized Arabic text")
    for row in rows:
        words = [w for w, _ in row]
        for left in (False, True):
            prefix = "keyboard/" if left else "editor/"
            # The keyboard's font must also be denied access to future words.
            baseline = ([shape(words[max(0, i-2):i+1])[-1] for i in range(len(words))]
                        if left else shape(words))
            measure(results[prefix+"unscored"], row, baseline, baseline)
            for name, model, options in (
                ("lexical", quantized, dict(context=False, chars=False)),
                ("characters", quantized, dict(context=False, lexical=False)),
                ("without_characters", quantized, dict(chars=False)),
                ("float", source, {}),
                ("quantized", quantized, {}),
            ):
                output = predict(model, words, baseline, left, **options)
                measure(results[prefix+name], row, output, baseline)
    return results


def font_predictor(path):
    import uharfbuzz as hb
    from fontTools.ttLib import TTFont
    from eval_font import shape_to_diacritized

    if digest(path) != "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37":
        raise ValueError("Expected the pinned TashkeelKitab.ttf")
    font = hb.Font(hb.Face(path.read_bytes()))
    with TTFont(path) as tt:
        names = tt.getGlyphOrder()

    def shape(words):
        result = shape_to_diacritized(font, names, " ".join(words)).split()
        if len(result) != len(words) or any(not parse(s) or parse(s)[0] != w
                                            for s, w in zip(result, words)):
            raise ValueError("Pinned font output failed alignment")
        return result

    return shape


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train", type=Path, required=True)
    parser.add_argument("--diagnostic", type=Path)
    parser.add_argument("--fit-budget", type=int, help="cap complete rows by bytes, maximum 8 MiB")
    parser.add_argument("--font", type=Path, default=Path(__file__).resolve().parents[1] / "dist/TashkeelKitab.ttf")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--report", type=Path, required=True)
    args = parser.parse_args()
    paths = [args.train, args.font, args.output, args.report]
    if args.diagnostic:
        paths.append(args.diagnostic)
    if len({p.resolve() for p in paths}) != len(paths):
        parser.error("Input, output and report files must be distinct")
    report = {"format": MAGIC.decode(), "python": platform.python_version(),
              "trainer_sha256": digest(Path(__file__)), "train_sha256": digest(args.train)}
    rows = []
    if args.diagnostic:
        from importlib.metadata import version
        report["diagnostic_sha256"] = digest(args.diagnostic)
        if report["train_sha256"] == report["diagnostic_sha256"]:
            parser.error("Training and diagnostic files are identical")
        stats = Counter()
        rows = list(segments(args.diagnostic, stats))
        report.update(diagnostic=stats, font_sha256=digest(args.font), fonttools=version("fonttools"),
                      uharfbuzz=version("uharfbuzz"))
        shape = font_predictor(args.font)
    model, report["training"] = train(args.train, rows)
    if digest(args.train) != report["train_sha256"]:
        raise ValueError("Training file changed during fitting")
    if args.fit_budget is not None:
        report.update(fit_budget=args.fit_budget, unpruned_features=len(model))
        model = compact(model, args.fit_budget)
    data = encode(model)
    quantized = decode(data)
    report.update(bytes=len(data), sha256=sha256(data).hexdigest(), features=len(model))
    if args.diagnostic:
        if digest(args.diagnostic) != report["diagnostic_sha256"]:
            raise ValueError("Diagnostic file changed during fitting")
        report["development_only"] = benchmark(rows, model, quantized, shape)
    for path, content in ((args.output, data), (args.report, (json.dumps(report, sort_keys=True, indent=2)+"\n").encode())):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    print(f"{len(data)} bytes  SHA-256 {report['sha256']}  {args.output}")


if __name__ == "__main__":
    main()
