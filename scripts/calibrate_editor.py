"""Learn conservative reading selection on validation data, then replay a frozen policy.

Rows are candidate traces from ios/Tools/calibrate_analysis.swift. Comparisons use
whole candidate words, never splice mutually inconsistent grammatical analyses.
"""
import argparse
from collections import Counter, defaultdict
from hashlib import sha256
import json
from pathlib import Path

from eval_font import DAGGER, load_eval_segments, parse_segment
from filter_prose import windows, words


def marks(text):
    bare, row = parse_segment(text)
    if len(row) != 1:
        raise ValueError("Expected one word")
    return bare, tuple(x.replace(DAGGER, "") for x in row[0][1])


def vowel(mark):
    return next((s for s in mark if s in "ًٌٍَُِْ"), "-")


def keys(parts, candidates):
    length, index, role, pos, uncertain, governed, carrier = parts
    original, scored, syntax = (vowel(c[-1]) for c in candidates)
    state = f"{uncertain}{governed}"
    group = "same" if original == syntax else "different"
    suffix = str(original + scored + syntax)
    return (f"{role}/{state}/{suffix}", f"{role}/{state}/{group}",
            f"{pos}/{state}/{suffix}", f"{pos}/{state}/{group}", f"*/{state}/{suffix}")


def examples(data, trace, forbidden):
    with trace.open(encoding="utf-8") as f:
        for raw, gold in load_eval_segments(data):
            overlap = any(x in forbidden for x in windows(words(raw)))
            group = []
            for idx, (word, expected) in enumerate(gold):
                fields = f.readline().rstrip("\n").split("\t")
                if len(fields) != 10 or int(fields[0]) != len(gold) or int(fields[1]) != idx:
                    raise ValueError("Candidate trace misaligned")
                forms = [marks(t) for t in fields[7:]]
                if any(t[0] != word for t in forms):
                    raise ValueError("Changed spelling")
                if overlap:
                    continue
                labels = tuple(s.replace(DAGGER, "") for s in expected)
                candidates = [t[1] for t in forms]
                group.append((fields[:7], labels, candidates))
            all_labeled = all(info[2] != "غير محسوم" for info, _, _ in group)
            for info, labels, candidates in group:
                yield info, labels, candidates, all_labeled
        if f.read():
            raise ValueError("Unexpected extra predictions")


def error(truth, prediction):
    wrong = sum(a != b for a, b in zip(truth, prediction, strict=True))
    return wrong + 2 * int(wrong > 0) + 3 * int(truth[-1] != prediction[-1])


def fit(data, rows, exclude):
    forbidden = {w for text, _ in load_eval_segments(exclude) for w in windows(words(text))}
    counts = defaultdict(Counter)
    n = 0
    for info, truth, choices, _ in examples(data, rows, forbidden):
        n += 1
        if choices[0] == choices[1] == choices[2]:
            continue
        loss = [error(truth, c) for c in choices]
        for key in keys(info, choices):
            bucket = counts[key]
            bucket["n"] += 1
            if vowel(choices[1][-1]) == "ِ":
                bucket["kasra"] += 1
                bucket["right_kasra"] += vowel(truth[-1]) == "ِ"
            for i, value in enumerate(loss):
                bucket[i] += value
    if not n or not counts:
        raise ValueError("Missing calibration disagreements")
    rules = {}
    exceptions = []
    for key, bucket in counts.items():
        if bucket["n"] < 24:
            continue
        if bucket["kasra"] >= 24 and bucket["right_kasra"] == 0:
            exceptions.append(key)
        best = min(range(3), key=lambda i: bucket[i])
        # Require a material gain over the trained lexical candidate.
        rules[key] = best if bucket[1] - bucket[best] > .05 * bucket["n"] else 1
    if not rules:
        raise ValueError("Insufficient calibration data")
    return dict(words=n, schema=1, rules=rules, exceptions=sorted(exceptions), validation=sha256(data.read_bytes()).hexdigest())


def replay(data, rows, policy):
    counts = defaultdict(Counter)
    for info, truth, choices, all_labeled in examples(data, rows, set()):
        rule = next((k for k in keys(info, choices) if k in policy["rules"]), None)
        pick = policy["rules"].get(rule, 1)
        # Mirror ReadingPolicy.select for unmarked input. An uncertain attachment
        # need not displace certain neighbors or reinterpret a suffix as case.
        uncertain = info[4] == "1"
        carrier = int(info[6])
        final = len(choices[0]) - 1
        prior, ranked, syntax = (vowel(c[-1]) for c in choices)
        inherited_kasra = carrier == final and prior == ranked == "ِ"
        if all_labeled and (not uncertain or carrier not in (-1, final)
                            or ranked in ("-", syntax) or inherited_kasra):
            pick = 2
        elif (not uncertain and carrier == final and info[2] in ("اسم مجرور", "مضاف إليه")
              and prior == syntax == "ِ" and ranked != prior):
            pick = 2
        elif ranked == "ِ" and rule not in policy["exceptions"]:
            # Respect the scorer's genitive evidence across an unresolved attachment.
            pick = 1
        for name, i in (("pinned", 0), ("model", 1), ("grammar", 2), ("selected", pick)):
            scores = counts[name]
            prediction = choices[i]
            scores["words"] += 1
            scores["letters"] += len(truth)
            scores["wrong_words"] += prediction != truth
            scores["wrong_letters"] += sum(x != y for x, y in zip(truth, prediction, strict=True))
            scores["endings"] += prediction[-1] == truth[-1]
            scores["wrong_kasra"] += "ِ" in prediction[-1] and "ِ" not in truth[-1]
            scores["right_kasra"] += "ِ" in prediction[-1] and "ِ" in truth[-1]
    if not counts:
        raise ValueError("Empty diagnostic")
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    folder = args.directory
    test = folder / "fadel-test.txt"
    policy = fit(folder / "fadel-val.txt", folder / "val.rows", test)
    args.output.write_text(json.dumps(policy, ensure_ascii=False, sort_keys=True), encoding="utf-8")
    print(json.dumps(replay(test, folder / "test.rows", policy), indent=2))
