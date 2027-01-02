"""Train offline Arabic character candidates and score reloaded artifacts on a development split."""
import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
from hashlib import file_digest, sha256
import json
import os
from pathlib import Path
import platform
import subprocess
import sys

for variable in ("OPENBLAS_NUM_THREADS", "VECLIB_MAXIMUM_THREADS", "MKL_NUM_THREADS", "OMP_NUM_THREADS"):
    os.environ[variable] = "1"

import numpy as np

import neural_model
import scorer

QA = Path(__file__).resolve().parents[1] / "docs" / "qa" / "offline"
sys.path.insert(0, str(QA))
import endings

CHAR = {c: i+1 for i, c in enumerate(scorer.LETTERS)}
EMPTY = bytes(4)


def annotations(path):
    if path is None:
        return {}
    rows = {}
    with path.open(encoding="utf-8-sig") as source:
        for line in source:
            item = json.loads(line)
            ordinal = item["segment"]
            labels = item["roles"]
            if (type(ordinal) is not int or ordinal < 1 or ordinal in rows
                    or item.get("reviewed") is not True
                    or not isinstance(item.get("source"), str) or not item["source"].strip()
                    or not isinstance(labels, list) or not any(labels)
                    or any(v is not None and (not isinstance(v, str) or not v.strip()) for v in labels)):
                raise ValueError("Expected unique, reviewed, sourced role annotations")
            rows[ordinal] = item["bare_sha256"], labels
    if not rows:
        raise ValueError("No role annotations")
    return rows


def signature(word):
    # The two edge letters on each side are the only cross-word features.
    return word[:2].ljust(2, b"\0") + word[-2:].rjust(2, b"\0")


def features(row):
    words = [bytes(CHAR[c] for c in word) for word, _ in row]
    edges = [EMPTY, EMPTY] + list(map(signature, words)) + [EMPTY, EMPTY]
    for i, word in enumerate(words):
        yield word, edges[i] + edges[i+1] + edges[i+3] + edges[i+4]


class Corpus:
    """Pack by word length to avoid per-character padding and keep CPU batches dense."""
    def __init__(self, rows, stats, annotations, vocabulary, *, fit, limit=0):
        groups = defaultdict(bytearray)
        role_ids = defaultdict(list)
        for ordinal, row in enumerate(rows, 1):
            labels = [None] * len(row)
            if ordinal in annotations:
                digest, labels = annotations.pop(ordinal)
                bare = " ".join(word for word, _ in row)
                if sha256(bare.encode()).hexdigest() != digest or len(labels) != len(row):
                    raise ValueError("Misaligned role annotations")
            stats["segments"] += 1
            for (word, neighbors), (_, reading), label in zip(features(row), row, labels, strict=True):
                length = len(word)
                groups[length].extend(word + neighbors + reading)
                role = -1
                if label is not None:
                    role = vocabulary.setdefault(label, len(vocabulary)) if fit else vocabulary.get(label, -2)
                    stats["annotated_words"] += 1
                    stats["unseen_roles"] += int(role == -2)
                role_ids[length].append(role)
                stats["words"] += 1
                stats["letters"] += length
                stats["marked_words"] += int(any(reading))
            if limit and stats["words"] >= limit:
                break
        if annotations:
            raise ValueError("Role annotations outside the selected segments")
        if not stats["marked_words"]:
            raise ValueError("Each split requires vocalized Arabic text")
        self.groups = []
        for length, buf in sorted(groups.items()):
            a = np.frombuffer(buf, dtype=np.uint8).reshape(-1, 2*length+16)
            self.groups.append((a[:, :length], a[:, length:-length], a[:, -length:],
                                np.array(role_ids[length], dtype=np.int32)))

    def batches(self, size, rng=None):
        blocks = []
        for group in self.groups:
            n = len(group[0])
            order = rng.permutation(n) if rng else None
            for i in range(0, n, size):
                blocks.append((group, order[i:i+size] if rng else slice(i, i+size)))
        if rng:
            rng.shuffle(blocks)
        for group, index in blocks:
            yield tuple(field[index] for field in group)


def corpora(args):
    stats, diag_stats = Counter(), Counter()
    diagnostic = list(scorer.segments(args.diagnostic, diag_stats))
    held = {tuple(w for w, _ in row) for row in diagnostic}
    windows = {g for row in diagnostic for g in scorer.grams(row)}
    exact, shared = set(), set()

    def fitting():
        for row in scorer.segments(args.train, stats, fit=True):
            words = tuple(w for w, _ in row)
            if words in held:
                exact.add(words)
            shared.update(g for g in scorer.grams(row) if g in windows)
            yield row

    vocabulary = {}
    train = Corpus(fitting(), stats, annotations(args.train_roles), vocabulary,
                   fit=True, limit=args.max_train_words)
    if args.train_roles and len(vocabulary) < 2:
        raise ValueError("Need at least two reviewed training roles")
    test = Corpus(diagnostic, diag_stats, annotations(args.diagnostic_roles), vocabulary, fit=False)
    stats["diagnostic_exact_segments"] = sum(tuple(w for w, _ in row) in exact for row in diagnostic)
    stats["diagnostic_shared_fivegrams"] = len(shared)
    stats["diagnostic_segments_with_shared_fivegram"] = sum(
        any(g in shared for g in scorer.grams(row)) for row in diagnostic)
    if held == exact:
        raise ValueError("Entire diagnostic overlaps training")
    return train, test, list(vocabulary), stats, diag_stats


def ratio(n, d):
    return n / d if d else None


def evaluate(model, data, size):
    totals = Counter()
    bins = np.zeros(10, dtype=np.float64)
    for words, context, gold, roles in data.batches(size):
        logits, role_logits, _ = model.forward(words, context)
        p = neural_model.softmax(logits)
        if not np.isfinite(p).all():
            raise ValueError("Invalid probabilities")
        pred = p.argmax(axis=2)
        wrong = pred != gold
        final = gold[:, -1]
        errors = wrong[:, -1]
        kasra = pred[:, -1] % 8 == 6
        totals.update(letters=gold.size, words=len(words), letter_errors=int(wrong.sum()),
                      word_errors=int(wrong.any(axis=1).sum()), ending_errors=int(errors.sum()),
                      required_marks=int((gold != 0).sum()), required_mark_errors=int((wrong & (gold != 0)).sum()),
                      required_endings=int((final != 0).sum()),
                      required_ending_errors=int((errors & (final != 0)).sum()),
                      false_ending_marks=int((errors & (final == 0)).sum()),
                      correct_final_kasra=int((kasra & (final % 8 == 6)).sum()),
                      excess_final_kasra=int((kasra & (final % 8 != 6)).sum()))
        confidence = p[:, -1].max(axis=1)
        bins += np.bincount(np.minimum(9, (10 * confidence).astype(int)),
                            weights=confidence - (~errors).astype(float), minlength=10)
        if role_logits is not None:
            valid = roles != -1
            totals["role_targets"] += int(valid.sum())
            totals["role_correct"] += int(((role_logits.argmax(axis=1) == roles) & valid).sum())
    n, m = totals["letters"], totals["words"]
    if not n or not m:
        raise ValueError("Empty diagnostic")
    return dict(totals, der=totals["letter_errors"]/n,
                internal_der=ratio(totals["letter_errors"] - totals["ending_errors"], n-m),
                required_der=ratio(totals["required_mark_errors"], totals["required_marks"]),
                wer=totals["word_errors"]/m, ending_accuracy=(m - totals["ending_errors"])/m,
                required_ending_accuracy=ratio(totals["required_endings"] - totals["required_ending_errors"],
                                               totals["required_endings"]),
                ending_ece_10=float(np.abs(bins).sum()/m),
                role_accuracy=ratio(totals["role_correct"], totals["role_targets"]))


def probe_output(model, text):
    """Restore original marked clusters verbatim on the controlled space-separated probes."""
    parsed = [scorer.parse(token) for token in text.split(" ")]
    if not all(parsed):
        raise ValueError("Unsupported probe token")
    row = [(word, labels) for word, labels, _ in parsed]
    output = []
    for (ids, context), (word, _, raw) in zip(features(row), parsed, strict=True):
        logits, _, _ = model.forward(np.frombuffer(ids, np.uint8)[None, :],
                                     np.frombuffer(context, np.uint8)[None, :])
        codes = logits[0].argmax(axis=1)
        output.append("".join(c + (typed or scorer.marks(int(code)))
                              for c, typed, code in zip(word, raw, codes, strict=True)))
    return " ".join(output)


def probes(model):
    rows = endings.fixtures()
    outputs = {s: probe_output(model, s) for s in dict.fromkeys(r["input"] for r in rows)}
    if not all(endings.intact(s, out) for s, out in outputs.items()):
        raise ValueError("Ending probe damaged original")
    failed = [r["id"] for r in rows if not endings.check(r, outputs[r["input"]])]
    return dict(targets=len(rows), failed=failed, passed=len(rows)-len(failed))


def revision():
    try:
        return subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=Path(__file__).resolve().parent,
                                       stderr=subprocess.DEVNULL, text=True).strip()
    except (OSError, subprocess.CalledProcessError):
        return None


def compare(args):
    paths = dict(train=args.train, diagnostic=args.diagnostic, train_roles=args.train_roles,
                 diagnostic_roles=args.diagnostic_roles, runner=Path(__file__),
                 model=Path(neural_model.__file__), scorer=Path(scorer.__file__),
                 ending_checker=Path(endings.__file__), probes=QA/"endings.tsv")

    def hashes():
        result = {}
        for name, path in paths.items():
            if path:
                with path.open("rb") as source:
                    result[name] = file_digest(source, "sha256").hexdigest()
        return result

    digests = hashes()
    if digests["train"] == digests["diagnostic"]:
        raise ValueError("Training and diagnostic files are identical")
    if args.diagnostic_roles and (not args.train_roles or digests["train_roles"] == digests["diagnostic_roles"]):
        raise ValueError("Provide separate training and diagnostic role annotations")
    if args.output.exists():
        raise FileExistsError("Use a new output directory")
    train, test, roles, stats, diag_stats = corpora(args)
    report = dict(development_only=True, utc=datetime.now(timezone.utc).isoformat(),
                  revision=revision(), sha256=digests, python=platform.python_version(),
                  numpy=np.__version__, platform=platform.platform(), epochs=args.epochs,
                  seed=args.seed, batch_size=args.batch_size, max_train_words=args.max_train_words,
                  training=stats, diagnostic=diag_stats, role_classes=len(roles),
                  candidates={})
    args.output.mkdir(parents=True, exist_ok=False)
    for encoder in ("conv", "rnn"):
        for context in ("left", "both"):
            variants = [("joint", []), ("split", [])]
            if roles:
                variants.append(("joint", roles))
            for heads, aux in variants:
                name = f"{encoder}-{context}-{heads}" + ("-roles" if aux else "")
                model = neural_model.Model(encoder, context, heads, aux, args.seed)
                steps = neural_model.train(model, lambda rng: train.batches(args.batch_size, rng),
                                           args.epochs, args.seed)
                entry = dict(steps=steps, parameters=sum(v.size for v in model.p.values()))
                for precision in ("float32", "int8"):
                    path = args.output / f"{name}-{precision}.npz"
                    digest = model.save(path, precision == "int8")
                    restored = neural_model.Model.load(path, digest)
                    metrics = evaluate(restored, test, args.batch_size)
                    entry[precision] = dict(file=path.name, bytes=path.stat().st_size,
                                            sha256=digest, metrics=metrics, probes=probes(restored))
                    print(f"{path.name} DER {metrics['der']:.3%} endings {metrics['ending_accuracy']:.3%}",
                          flush=True)
                report["candidates"][name] = entry
    if hashes() != digests:
        raise ValueError("Inputs changed during comparison")
    (args.output / "report.json").write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False)
                                              + "\n", encoding="utf-8")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("train", "diagnostic", "output"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--train-roles", type=Path)
    parser.add_argument("--diagnostic-roles", type=Path)
    parser.add_argument("--epochs", type=int, default=2)
    parser.add_argument("--batch-size", type=int, default=512)
    parser.add_argument("--max-train-words", type=int, default=0, help="Stop after a complete segment (0 = all)")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()
    if min(args.epochs, args.batch_size) < 1 or min(args.max_train_words, args.seed) < 0:
        parser.error("Invalid training budget or seed")
    compare(args)


if __name__ == "__main__":
    main()
