#!/usr/bin/env python3
"""Remove duplicate prose and held-out five-word windows from supplemental training text."""

import argparse
import re
from hashlib import sha256
from itertools import chain
from pathlib import Path
from tempfile import TemporaryDirectory

from eval_font import WORD_RE, parse_segment

UNMARK = str.maketrans("أآإٱىة", "اااايه", "ـًٌٍَُِّْٰ")


def words(line):
    # Normalize only for comparison. Do not change the retained labels.
    return tuple(re.findall("[ء-غف-ي]+", line.translate(UNMARK)))


def windows(row):
    return zip(*(row[i:] for i in range(5)))


def news_segments(lines):
    """Split slash-separated WikiNews alternatives where the base letters differ."""
    for line in lines:
        segment = []
        for token in line.split():
            forms = token.split("/")
            if all(WORD_RE.fullmatch(form) for form in forms):
                plain = {parse_segment(form)[0] for form in forms}
                if len(plain) == 1:
                    segment.append(plain.pop())
                    continue
            if segment:
                yield " ".join(segment)
                segment = []
        if segment:
            yield " ".join(segment)


def clean_lines(lines, held_out):
    forbidden = set()
    for text in held_out:
        forbidden.update(windows(words(text)))
    if not forbidden:
        raise ValueError("Expected held-out prose containing five-word windows")
    seen = set()
    for text in lines:
        row = words(text)
        if len(row) < 5 or any(span in forbidden for span in windows(row)):
            continue
        key = sha256(" ".join(row).encode()).digest()
        if key not in seen:
            seen.add(key)
            yield text.rstrip()


def read(paths):
    for path in paths:
        with path.open(encoding="utf-8-sig") as source:
            if not path.stat().st_size:
                raise ValueError(f"Empty corpus: {path}")
            yield from source


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train", nargs="+", required=True, type=Path)
    parser.add_argument("--exclude", nargs="+", required=True, type=Path)
    parser.add_argument("--news", nargs="+", default=[], type=Path, help="multi-reference exclusions")
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.output.resolve() in {p.resolve() for p in args.train + args.exclude + args.news}:
        parser.error("Choose an output separate from your inputs")
    excluded = chain(read(args.exclude), news_segments(read(args.news)))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as folder:
        result = Path(folder) / args.output.name
        count = 0
        with result.open("w", encoding="utf-8", newline="\n") as out:
            for count, text in enumerate(clean_lines(read(args.train), excluded), start=1):
                out.write(text + "\n")
        if not count:
            parser.error("No training examples survived filtering")
        result.replace(args.output)
    print(f"Retained {count:,} supplemental training lines")


if __name__ == "__main__":
    main()
