"""Strict local inputs and leakage checks for offline Arabic evaluation."""

import argparse
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path
import re
import sys
import unicodedata

PROSE = ("msa", "classical", "educational")
MIN_SENTENCES = dict.fromkeys(PROSE, 1000) | {"poetry": 500, "dialect": 100}
SPLITS = {"train", "development", "calibration", "diagnostic", "blind", "challenge"}
EVALUATED = {"blind", "challenge"}
LINEAGE = ("doc", "author", "work", "edition", "family")
FOLD = str.maketrans("أإآٱةى", "ااااهي", "ـ")


def require(ok, message):
    if not ok:
        raise ValueError(message)


def unique(pairs):
    obj = dict(pairs)
    require(len(obj) == len(pairs), "duplicate JSON key")
    return obj


def invalid_number(_):
    raise ValueError("non-finite number")


def decode(text):
    return json.loads(text, object_pairs_hook=unique, parse_constant=invalid_number)


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def label(value):
    # Opaque public taxonomy codes, never passage text in aggregate reports.
    require(isinstance(value, str) and re.fullmatch(r"[A-Za-z0-9_.:-]{1,100}", value),
            "expected a nonempty identifier")
    return value


def rows(path):
    with path.open(encoding="utf-8") as stream:
        for line in stream:
            row = decode(line)
            require(isinstance(row, dict), "expected a JSON object per line")
            yield row


def indexed(path):
    result = {}
    for row in rows(path):
        key = label(row["id"])
        require(key not in result, "duplicate row ID")
        result[key] = row
    require(result, "empty JSONL file")
    return result


def normalized(text):
    text = unicodedata.normalize("NFKD", text).translate(FOLD)
    bare = "".join(c for c in text if unicodedata.category(c) not in {"Mn", "Cf"})
    return tuple(re.findall(r"[ء-غف-ي]+", bare))


def audit(records):
    """Count rows with a conflict on each axis. Never emit source material."""
    seen = defaultdict(dict)
    conflicts, sizes, blind = Counter(), Counter(), Counter()
    docs = defaultdict(set)
    paired = set()
    # Check the independent sets before derived challenges, irrespective of file order.
    for row in sorted(records.values(), key=lambda r: r["split"] == "challenge"):
        split = row["split"]
        require(split in SPLITS, "unknown split")
        sizes[split] += 1
        register = label(row["register"])
        label(row["license"])
        for key in LINEAGE:
            label(row[key])
        text = row["text"]
        tokens = normalized(text)
        require(tokens, "no Arabic tokens")
        if split in EVALUATED:
            reviewers = row["reviewers"]
            require(isinstance(reviewers, list) and len(reviewers) == 2 and
                    len(set(map(label, reviewers))) == 2, "two independent reviewers required")
            label(row["adjudication"])
        if split == "challenge":
            base = records[row["parent"]]
            require(base["split"] == "blind" and all(base[k] == row[k] for k in (*LINEAGE, "register")),
                    "challenge must link to its blind source")
            pair = (base["id"], label(row["variant"]))
            require(pair not in paired, "duplicate challenge variant")
            paired.add(pair)
            # Derived examples may share blind material, never training material.
            split = "blind"
        elif split == "blind":
            blind[register] += 1
            docs[register].add(row["doc"])

        axes = {key: [row[key]] for key in LINEAGE}
        axes["five_token"] = zip(*(tokens[i:] for i in range(5)))
        axes["verbatim"] = [text]
        axes["normalized"] = [tokens]
        for axis, values in axes.items():
            hit = False
            for value in values:
                prior = seen[axis].get(value)
                if prior is not None and (prior != split or
                        (axis in {"verbatim", "normalized"} and row["split"] != "challenge")):
                    hit = True
                # A later blind row must still detect training overlap after a collision.
                seen[axis].setdefault(value, split)
            conflicts[axis] += int(hit)
    failures = [f"overlap:{k}" for k, n in conflicts.items() if n]
    failures += [f"missing:{s}" for s in sorted(SPLITS - sizes.keys())]
    for register, minimum in MIN_SENTENCES.items():
        if blind[register] < minimum or len(docs[register]) < 2:
            failures.append(f"sparse:{register}")
    return dict(sizes=sizes, blind=blind, documents={k: len(v) for k, v in docs.items()},
                overlaps=conflicts, failures=failures)


def run(main):
    try:
        report = main()
        print(json.dumps(report, sort_keys=True, allow_nan=False))
        return int(bool(report["failures"]))
    except (ValueError, TypeError, IndexError, KeyError, OSError, AttributeError, OverflowError) as error:
        # No raw IDs, paths or text from a failed private fixture.
        reason = str(error) if type(error) is ValueError else type(error).__name__
        print(f"Invalid or missing input: {reason}", file=sys.stderr)
        return 2


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("corpus", type=Path)
    args = parser.parse_args()
    return audit(indexed(args.corpus)) | dict(schema=1, corpus_sha256=digest(args.corpus))


if __name__ == "__main__":
    sys.exit(run(main))
