"""Score the pinned Kitab face or one external Unicode prediction per input."""

import argparse
import csv
import hashlib
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
VOWELS = "ًٌٍَُِْ"
MARKS = VOWELS + "ّٰ"
COUNT = 28


def split(text):
    units = []
    for scalar in text:
        if scalar in MARKS:
            if not units or units[-1][0].isspace():
                raise ValueError("unattached mark")
            units[-1] += scalar
        else:
            units.append(scalar)
    return units


def position(row, units):
    word, offset = int(row["word"]), int(row["offset"])
    starts = [i for i, u in enumerate(units) if i == 0 or units[i - 1] == " "]
    if word < 1 or word > len(starts) or offset >= 0:
        raise ValueError(row["id"])
    end = starts[word] - 1 if word < len(starts) else len(units)
    i = end + offset
    if i < starts[word - 1] or units[i][0] != row["letter"]:
        raise ValueError(row["id"])
    return i


def fixtures():
    with (HERE / "endings.tsv").open(encoding="utf-8", newline="") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))
    if len(rows) != COUNT or len({r["id"] for r in rows}) != COUNT:
        raise ValueError("missing or duplicate ending probes")
    for r in rows:
        if not all(r.values()) or len(r["vowel"]) != 1 or r["vowel"] not in VOWELS:
            raise ValueError("invalid probe")
        position(r, split(r["input"]))
    return rows


def intact(text, output):
    source = split(text)
    try:
        actual = split(output)
    except ValueError:
        return False
    if len(source) != len(actual):
        return False
    for original, result in zip(source, actual, strict=True):
        if original[0] != result[0] or (len(original) > 1 and original != result):
            return False
        if len(result) != len(set(result)) or sum(c in VOWELS for c in result) > 1:
            return False
    return True


def check(row, output):
    i = position(row, split(row["input"]))
    return intact(row["input"], output) and (
        "".join(c for c in split(output)[i] if c in VOWELS) == row["vowel"]
    )


def predict(font_path, inputs):
    sys.path.insert(0, str(ROOT / "scripts"))
    import eval_font as evaluator
    import uharfbuzz as hb
    from fontTools.ttLib import TTFont

    with TTFont(font_path) as tt:
        names = tt.getGlyphOrder()
    font = hb.Font(hb.Face(hb.Blob(font_path.read_bytes())))
    return {s: evaluator.shape_to_diacritized(font, names, s) for s in inputs}


def unique(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate input key")
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--kitab-ttf", type=Path)
    source.add_argument("--outputs", type=Path, help="JSON object mapping inputs to Unicode predictions")
    parser.add_argument("--compare", type=Path, help="compare with a previous report instead of requiring all passes")
    args = parser.parse_args()
    rows = fixtures()
    inputs = list(dict.fromkeys(r["input"] for r in rows))
    artifact = args.outputs or args.kitab_ttf or ROOT / "dist/TashkeelKitab.ttf"
    outputs = (json.loads(artifact.read_text(encoding="utf-8"), object_pairs_hook=unique)
               if args.outputs else predict(artifact, inputs))
    if not isinstance(outputs, dict) or set(outputs) != set(inputs) or any(
        not isinstance(v, str) or not v.strip() for v in outputs.values()
    ):
        raise ValueError("one nonempty output per distinct probe input required")
    failed = [r["id"] for r in rows if not check(r, outputs[r["input"]])]
    digest = hashlib.sha256((HERE / "endings.tsv").read_bytes()).hexdigest()
    report = dict(artifact_sha256=hashlib.sha256(artifact.read_bytes()).hexdigest(),
                  fixture_sha256=digest, targets=len(rows), failed=failed, outputs=outputs)
    print(json.dumps(report, ensure_ascii=False, indent=2))
    if args.compare:
        old = json.loads(args.compare.read_text(encoding="utf-8"), object_pairs_hook=unique)
        if old["fixture_sha256"] != digest or old["targets"] != len(rows) or set(old["outputs"]) != set(inputs):
            raise ValueError("incompatible baseline")
        previous = [r["id"] for r in rows if not check(r, old["outputs"][r["input"]])]
        if previous != old["failed"]:
            raise ValueError("inconsistent baseline")
        return int(any(not intact(s, outputs[s]) for s in inputs) or bool(set(failed) - set(previous)))
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
