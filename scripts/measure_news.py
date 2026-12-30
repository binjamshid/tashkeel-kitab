"""Paired WikiNews multi-reference development diagnostic on aligned Arabic tokens."""
from argparse import ArgumentParser
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import subprocess

from probe_options import model_arguments, probe_arguments
from eval_font import WORD_RE, hb, TTFont, parse_segment, shape_to_diacritized

ROOT = Path(__file__).resolve().parents[1]


def segments(raw, stats):
    for line in raw.splitlines():
        batch = []
        for token in line.split():
            variants = token.split("/")
            if all(WORD_RE.fullmatch(v) for v in variants):
                options = [parse_segment(v)[1][0] for v in variants]
                if len({bare for bare, _ in options}) == 1:
                    if len(options) > 1:
                        stats["multiple_references"] += 1
                    batch.append((options[0][0], [marks for _, marks in options]))
                    continue
                stats["unaligned_tokens"] += 1
            else:
                stats["boundary_tokens"] += 1
            if batch:
                yield batch
                batch = []
        if batch:
            yield batch


def evaluate(items, predictions):
    stats = Counter()
    for row, prediction in zip(items, predictions, strict=True):
        for (word, options), (predicted, marks) in zip(row, parse_segment(prediction)[1], strict=True):
            if word != predicted:
                raise ValueError("Spelling changed")
            stats["words"] += 1
            stats["letters"] += len(word)
            stats["wrong_words"] += int(marks not in options)
            # One complete alternative per token, no mixing across positions.
            stats["letter_errors"] += min(sum(a != b for a, b in zip(g, marks, strict=True)) for g in options)
            stats["ending_errors"] += not any(g[-1] == marks[-1] for g in options)
            if "ِ" in marks[-1]:
                stats["correct_kasra" if any("ِ" in g[-1] for g in options) else "excess_kasra"] += 1
    if not stats["words"]:
        raise ValueError("Empty aligned set")
    return stats


def main():
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("file", type=Path)
    cli.add_argument("--font", type=Path, required=True)
    model_arguments(cli)
    cli.add_argument("--editor", type=Path, required=True)
    cli.add_argument("--model", type=Path, default=ROOT / "ios/Resources/ArabicScorer.bin")
    cli.add_argument("--editor-font", type=Path, default=ROOT / "dist/TashkeelKitab.ttf")
    args = cli.parse_args()
    coverage = Counter()
    items = list(segments(args.file.read_text(encoding="utf-8-sig"), coverage))
    plain = [" ".join(w for w, _ in r) for r in items]
    original = ROOT / "dist/TashkeelKitab.ttf"
    report = dict(coverage=coverage, segments=len(items), data_sha256=sha256(args.file.read_bytes()).hexdigest())
    for name, file in (("reference", original), ("candidate", args.font)):
        with TTFont(file) as t:
            order = t.getGlyphOrder()
        font = hb.Font(hb.Face(file.read_bytes()))
        report[name] = evaluate(items, (shape_to_diacritized(font, order, s) for s in plain))
        report[name + "_sha256"] = sha256(file.read_bytes()).hexdigest()
    report["model_sha256"] = sha256(args.model.read_bytes()).hexdigest()
    report["editor_font_sha256"] = sha256(args.editor_font.read_bytes()).hexdigest()
    params, identities = probe_arguments(args.sentence, args.selection, args.syntax)
    report.update(identities)
    p = subprocess.run([args.editor, args.editor_font, args.model, *params],
                       input="".join(s + "\n" for s in plain), text=True, stdout=subprocess.PIPE, check=True)
    report["editor"] = evaluate(items, (s.split("\t", 1)[1] for s in p.stdout.splitlines()))
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
