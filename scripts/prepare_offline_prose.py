"""Derive a local, deduplicated training split without changing source marks."""
from argparse import ArgumentParser
from itertools import chain
from pathlib import Path
from filter_prose import clean_lines, news_segments, read
from train_context import training_lines


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    root = args.directory
    held = chain(read([root / "fadel-test.txt", root / "fadel-val.txt"]),
                 news_segments(read([root / "news-test.diac"])))
    source = chain.from_iterable(training_lines(root / name)
                                for name in ("fadel-train.txt", "wiki-train.jsonl"))
    count = 0
    with (root / "context-train.txt").open("x", encoding="utf-8") as out:
        for count, row in enumerate(clean_lines(source, held), 1):
            print(row, file=out)
    if not count:
        raise ValueError("empty training set")
    print(f"Retained {count:,} training segments")


if __name__ == "__main__":
    main()
