"""Score pending-word predictions from the real Swift prefix-only path."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import time

from eval_font import DAGGER, load_eval_segments, parse_segment
from measure_news import ROOT, segments


def score(rows, predictions, *, ignore_dagger, committed=False):
    counts = Counter()
    for row, output in zip(rows, predictions, strict=True):
        mode, text = output.split("\t", 1)
        if mode != ("accepted" if committed else "0"):
            raise ValueError("Wrong keyboard context in replay")
        for (base, options), (actual, marks) in zip(row, parse_segment(text)[1], strict=True):
            if base != actual:
                raise ValueError("Changed base letters")
            if ignore_dagger:
                marks = tuple(m.replace(DAGGER, "") for m in marks)
                options = [tuple(m.replace(DAGGER, "") for m in op) for op in options]
            counts["words"] += 1
            counts["letters"] += len(base)
            counts["ending_errors"] += all(marks[-1] != option[-1] for option in options)
            counts["letter_errors"] += min(sum(a != b for a, b in zip(marks, option, strict=True)) for option in options)
            counts["word_errors"] += marks not in options
            if "ِ" in marks[-1]:
                counts["correct_kasra" if any("ِ" in op[-1] for op in options) else "excess_kasra"] += 1
    if not counts["words"]:
        raise ValueError("Empty composition diagnostic")
    return counts


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    parser.add_argument("--news", action="store_true")
    parser.add_argument("--probe", type=Path, required=True)
    parser.add_argument("--keys", type=Path)
    parser.add_argument("--committed", action="store_true",
                        help="Feed back the keyboard's own preceding outputs, never reference vowels")
    args = parser.parse_args()
    font = ROOT / "dist/TashkeelKitab.ttf"
    model = ROOT / "ios/Resources/ArabicScorer.bin"
    coverage = Counter()
    if args.news:
        rows = list(segments(args.file.read_text(encoding="utf-8-sig"), coverage))
    else:
        rows = [[(word, [labels]) for word, labels in row] for _, row in load_eval_segments(args.file)]
    identity = sha256(args.keys.read_bytes()).hexdigest() if args.keys else None
    extra = [args.keys, identity] if identity else []
    if args.committed:
        extra.append("--committed")
    raw = "".join(" ".join(w for w, _ in row)+"\n" for row in rows)
    start = time.monotonic()
    result = subprocess.run([args.probe, font, model, *extra], text=True, input=raw, stdout=subprocess.PIPE, check=True)
    elapsed = time.monotonic() - start
    counts = score(rows, result.stdout.splitlines(), ignore_dagger=not args.news, committed=args.committed)
    context = "two preceding accepted predictions plus current" if args.committed else "two preceding unmarked words plus current"
    print(json.dumps(dict(surface="keyboard", context=context, probe_sha256=sha256(args.probe.read_bytes()).hexdigest(),
                          words_per_second=counts["words"]/elapsed, coverage=coverage,
                          input_sha256=sha256(args.file.read_bytes()).hexdigest(),
                          font_sha256=sha256(font.read_bytes()).hexdigest(), model_sha256=sha256(model.read_bytes()).hexdigest(),
                          keys_sha256=identity, counts=counts), indent=2))


if __name__ == "__main__":
    main()
