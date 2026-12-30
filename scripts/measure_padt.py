"""Development diagnostics on a local Arabic PADT or PUD CoNLL-U split.

Import no PADT annotations into the product. Reassemble the surface including
multiword tokens for context, and score only intact one-word annotations.
UD syntax is not a proof of a classical Arabic governor or rationale.
"""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess

from probe_options import model_arguments, probe_arguments
from syntax_metrics import metrics, relation_report

ROOT = Path(__file__).resolve().parents[1]
ARABIC = re.compile("[ء-غف-ي]+")
MARK = re.compile("[ً-ْٰ]")
NOMINAL = {"Nom": "مرفوع", "Acc": "منصوب", "Gen": "مجرور"}
MOOD = {"Ind": "مرفوع", "Sub": "منصوب", "Jus": "مجزوم"}
SPLITS = {
    "pud-test": "befc6dd18b5b8803644ae8208e2e5f52c0957a36437627c05110914ec42281a3",
    "dev": "0d95ee511cf2f26a64e229e86e5e9b37851555ebc8b53c5ebb261f2dfbc185e7",
    "test": "793c87bf173d491af2092ef7f87b04a2cf6c596490e7347a2065058a053a6389",
}


def fields(raw):
    return dict(pair.split("=", 1) for pair in raw.split("|") if "=" in pair)


def sentences(text, stats):
    for block in re.split(r"\n\s*\n", text.strip()):
        tokens, targets = [], []
        offset = last = skip = 0
        for line in block.splitlines():
            if not line or line.startswith("#"):
                continue
            columns = line.split("\t")
            if len(columns) != 10:
                raise ValueError("Invalid column count")
            i, form, _, pos, _, feats, _, _, _, misc = columns
            if "." in i:
                stats["empty_nodes"] += 1
                continue
            if "-" in i:
                start, end = map(int, i.split("-"))
                if start != last + 1 or end <= start or skip > last:
                    raise ValueError("Malformed multiword span")
                skip = end
                stats["multiword_forms"] += 1
            else:
                if int(i) != last + 1:
                    raise ValueError("Nonconsecutive token")
                last = int(i)
                if last <= skip:
                    stats["fused_parts"] += 1
                    continue
                stats["simple_tokens"] += 1
                attrs = fields(feats)
                axis, state = None, None
                if pos in {"NOUN", "ADJ", "PROPN", "NUM"} and attrs.get("Case") in NOMINAL:
                    axis, state = "case", NOMINAL[attrs["Case"]]
                if pos in {"VERB", "AUX"} and attrs.get("Mood") in MOOD:
                    axis, state = "mood", MOOD[attrs["Mood"]]
                if not axis:
                    stats["other_features"] += 1
                elif not ARABIC.fullmatch(form):
                    stats["unsupported_form"] += 1
                else:
                    vform = fields(misc).get("Vform", "")
                    mark = None
                    if MARK.sub("", vform) == form:
                        mark = "".join(sorted(re.search("[ً-ْٰ]*$", vform)[0].replace("ٰ", "")))
                    else:
                        stats["unaligned_vform"] += 1
                    targets.append((offset, len(form), axis, state, mark))
            tokens.append(form)
            offset += len(form.encode("utf-16-le"))//2 + 1
        if skip > last:
            raise ValueError("Incomplete multiword span")
        if tokens:
            stats["sentences"] += 1
            yield " ".join(tokens), targets


def score(lines, output):
    counters = defaultdict(Counter)
    confusion = defaultdict(Counter)
    for (_, targets), row in zip(lines, output, strict=True):
        words = {w["offset"]: w for w in row}
        if len(words) != len(row):
            raise ValueError("Duplicate occurrence")
        for start, size, axis, state, mark in targets:
            item = words.get(start)
            if not item or item["length"] != size:
                raise ValueError("Missing or shifted occurrence")
            bucket = counters[axis]
            bucket["total"] += 1
            if mark is not None:
                bucket["surface_total"] += 1
                bucket["surface_correct"] += "".join(sorted(item["ending"].replace("ٰ", ""))) == mark
            prediction = item["state"]
            verb = item["pos"].startswith("فعل مضارع")
            noun = item["pos"].startswith(("اسم", "صفة", "عدد"))
            typed = (axis == "case" and noun and prediction in NOMINAL.values()) or (
                axis == "mood" and verb and prediction in MOOD.values())
            if not typed:
                bucket["unresolved"] += 1
                prediction = "unresolved"
            elif item["conflict"]:
                bucket["conflicting"] += 1
                prediction = "conflict"
            else:
                bucket["offered"] += 1
                bucket["correct"] += state == prediction
                if not item["uncertain"]:
                    bucket["unflagged"] += 1
                    bucket["unflagged_correct"] += state == prediction
            confusion[axis][state, prediction] += 1
    if set(counters) != {"case", "mood"}:
        raise ValueError("Missing case or mood examples")
    return dict(counts=counters, metrics={key: metrics(value) for key, value in confusion.items()},
                confusion={key: {f"{a} → {b}": n for (a, b), n in sorted(value.items())}
                           for key, value in confusion.items()})


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("data", type=Path)
    p.add_argument("--split", choices=SPLITS, required=True)
    p.add_argument("--editor", type=Path, required=True)
    p.add_argument("--font", type=Path, default=ROOT / "dist/TashkeelKitab.ttf")
    model_arguments(p)
    args = p.parse_args()
    raw = args.data.read_bytes()
    digest = sha256(raw).hexdigest()
    if digest != SPLITS[args.split]:
        raise ValueError("Expected the unchanged UD Arabic r2.17 split")
    coverage = Counter()
    rows = list(sentences(raw.decode("utf-8-sig"), coverage))
    model = ROOT / "ios/Resources/ArabicScorer.bin"
    params, identities = probe_arguments(args.sentence, args.selection, args.syntax)
    result = subprocess.run([args.editor, args.font, model, *params, "--morphology"],
                            input="".join(text+"\n" for text, _ in rows), text=True,
                            stdout=subprocess.PIPE, check=True)
    lines = list(map(json.loads, result.stdout.splitlines()))
    report = score(rows, lines)
    report["relations"] = relation_report(raw.decode("utf-8-sig"), rows, lines)
    if report["relations"]["coverage"]["simple_nominals_with_case"] != report["counts"]["case"]["total"]:
        raise ValueError("Nominal coverage differs between the two diagnostic passes")
    report.update(coverage=coverage, corpus_sha256=digest, split=args.split,
                  editor_sha256=sha256(args.editor.read_bytes()).hexdigest(),
                  font_sha256=sha256(args.font.read_bytes()).hexdigest(),
                  scorer_sha256=sha256(model.read_bytes()).hexdigest(), **identities)
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
