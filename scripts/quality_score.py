"""Score aligned, independently reviewed Arabic occurrences against a paired baseline."""

import argparse
from collections import Counter, defaultdict
from pathlib import Path
import re
import sys
import unicodedata

from quality_data import (EVALUATED, MIN_SENTENCES, audit, decode, digest, indexed,
                          label, require, run)
from quality_stats import Counts, compare

VOWELS = "ًٌٍَُِْ"
MARKS = VOWELS + "ّٰ"
WORD = re.compile(f"(?:[ء-غف-يٱ][{MARKS}]*)+")
GRAMMAR = ("role", "state", "sign", "status", "head", "governor", "cause", "rationale", "segmentation")
SURFACES = ("editor", "keyboard", "font")
HIGH = .98


def clusters(form):
    require(isinstance(form, str) and WORD.fullmatch(form), "expected one Arabic word")
    units = []
    for c in form:
        if c in MARKS:
            require(c not in units[-1] and
                    (c not in VOWELS or not any(x in VOWELS for x in units[-1])),
                    "duplicate or contradictory marks")
            units[-1] += c
        else:
            units.append(c)
    return units


def validate_reading(reading, original, structured):
    units = clusters(reading["form"])
    require(len(units) == len(original), "changed length")
    for old, new in zip(original, units, strict=True):
        # Existing marks must remain on the same base and in original scalar order.
        it = iter(new)
        require(all(c in it for c in old), "changed letters or manual marks")
    require(type(reading["carrier"]) is int and 0 <= reading["carrier"] < len(units),
            "invalid carrier")
    expected = {"form", "carrier"}
    if structured:
        expected.update(GRAMMAR)
        for key in GRAMMAR[:-1]:
            label(reading[key])
        require(reading["status"] in {"visible", "estimated", "local", "none"}, "unknown sign status")
        cuts = reading["segmentation"]
        require(isinstance(cuts, list) and all(type(i) is int and 0 < i < len(units) for i in cuts)
                and cuts == sorted(set(cuts)), "invalid segmentation")
    require(set(reading) == expected, "unexpected or missing reading fields")
    return reading | {"form": [unicodedata.normalize("NFD", u[1:]) for u in units]}


def witness_scores(expected, actual):
    def validate(item):
        if item is None:
            return
        kind = item["class"]
        require(kind in {"verified", "partial", "possible", "outside", "conflict", "unavailable",
                         "illustrative"}, "unknown match class")
        if kind in {"outside", "conflict", "unavailable", "illustrative"}:
            require(set(item) == {"class"}, "attribution on a refusal")
            return
        require(set(item) == {"class", "source", "edition", "locator", "span", "locus", "argument",
                              "variants"}, "incomplete witness")
        for key in ("source", "edition", "locator", "argument"):
            label(item[key])
        for key in ("span", "locus"):
            start, end = item[key]
            require(type(start) is type(end) is int and 0 <= start < end, "invalid witness span")
        require(item["span"][0] <= item["locus"][0] < item["locus"][1] <= item["span"][1],
                "locus outside witness")
        variants = item["variants"]
        require(isinstance(variants, list) and variants and variants == sorted(set(map(label, variants))),
                "expected unique ordered variants")

    validate(expected)
    validate(actual)
    result = {}
    if expected is not None or actual is not None:
        match = actual == expected
        kind = (expected or {}).get("class")
        inferred = (actual or {}).get("class")
        result["reference"] = (int(match), 1)
        wrong_source = actual and "source" in actual and any(
            actual[k] != (expected or {}).get(k) for k in ("source", "edition", "locator", "span"))
        result["false_attribution"] = (int(not match and (inferred == "verified" or bool(wrong_source))), 1)
        if kind:
            result["match_" + kind] = (int(match), 1)
        for key in expected or {}:
            result["witness_" + key] = (int((actual or {}).get(key) == expected[key]), 1)
    return result


def reviewed_readings(gold, original):
    """Validate a reference independently of any system prediction."""
    require(type(gold["mandatory"]) is type(gold["unresolved"]) is type(gold["oov"]) is bool,
            "expected boolean flags")
    suffix = gold["suffix"]
    require(suffix is None or type(suffix) is int and 0 < suffix < len(original), "invalid suffix")
    options = gold["readings"]
    require(isinstance(options, list) and options, "missing acceptable readings")
    allowed = [validate_reading(r, original, True) for r in options]
    require(all(r not in allowed[:i] for i, r in enumerate(allowed)), "duplicate gold reading")
    if suffix is not None:
        require(all(r["carrier"] < suffix and suffix in r["segmentation"] for r in allowed),
                "carrier must precede attached suffix")
    return allowed


def evaluate(gold, pred, source, surface):
    """Return additive numerator/denominator pairs. A missing denominator is never a pass."""
    editor = surface == "editor"
    original = clusters(source)
    require(surface in SURFACES, "unknown surface")
    allowed = reviewed_readings(gold, original)
    options = gold["readings"]
    suffix = gold["suffix"]
    if not editor:
        allowed = [{k: r[k] for k in ("form", "carrier")} for r in allowed]

    require(set(pred) == {"id", "confidence", "readings", "abstain", "witness"} and
            pred["id"] == gold["id"], "invalid prediction")
    ranked = pred["readings"]
    require(isinstance(ranked, list) and 1 <= len(ranked) <= 3, "expected one to three readings")
    ranked = [validate_reading(r, original, editor) for r in ranked]
    require(all(r not in ranked[:i] for i, r in enumerate(ranked)), "duplicate prediction")
    conf = pred["confidence"]
    require(type(conf) in (int, float) and 0 <= conf <= 1, "invalid confidence")
    abstain = pred["abstain"] is not None
    if abstain:
        label(pred["abstain"])
        require(conf < HIGH, "confident abstention")
    top = ranked[0]
    ambiguous = len(allowed) > 1 or gold["unresolved"]
    whole = top in allowed and not abstain
    top3 = any(r in allowed for r in ranked)
    scores = {"top1": (int(whole), 1), "top3": (int(top3), 1), "unresolved": (int(abstain), 1),
              "unsafe_certainty": (int(gold["unresolved"] and not abstain), 1),
              "brier": ((conf - int(top in allowed)) ** 2, 1)}
    if abstain:
        scores["abstain_" + pred["abstain"]] = (1, 1)
    bucket = min(int(conf * 10), 9)
    scores[f"bin_{bucket}_correct"] = (int(top in allowed), 1)
    scores[f"bin_{bucket}_confidence"] = (conf, 1)
    for cutoff in (50, 80, 90, 98):
        selected = conf >= cutoff / 100 and not abstain
        scores[f"coverage_{cutoff}"] = (int(selected), 1)
        scores[f"risk_{cutoff}"] = (int(selected and not whole), int(selected))

    if editor:
        scores.update(witness_scores(gold["witness"], pred["witness"]))
    else:
        require(pred["witness"] is None, "unexpected witness attribution")
    mandatory = gold["mandatory"]
    success = (top3 if ambiguous else whole) and scores.get("reference", (1,))[0]
    scores["mandatory_error"] = (int(mandatory and not success), int(mandatory))
    if gold["unresolved"]:
        scores["required_uncertainty"] = (int(abstain), 1)
    if ambiguous:
        scores["ambiguous_top3"] = (int(top3), 1)
        return scores  # Never pick a different acceptable analysis for each field.

    answer = allowed[0]
    i = answer["carrier"]
    target, actual = answer["form"], top["form"]
    carrier = i == top["carrier"] and target[i] == actual[i] and not abstain
    scores.update(whole=(int(whole), 1), carrier=(int(carrier), 1), last=(int(target[-1] == actual[-1]), 1),
                  high_precision=(int(whole and conf >= HIGH), int(conf >= HIGH)),
                  high_coverage=(int(conf >= HIGH), 1))
    if suffix is not None:
        scores["suffix"] = (int(target[suffix:] == actual[suffix:]), 1)
    if target[i]:
        scores["required"] = (int(carrier), 1)
    else:
        scores["null_fp"] = (int(bool(actual[i])), 1)
    scores["excess_kasra"] = (int("ِ" in actual[i] and "ِ" not in target[i]), 1)
    scores["correct_kasra"] = (int("ِ" in actual[i] and "ِ" in target[i] and carrier), 1)
    if options[0]["state"] == "gen":
        scores["genitive"] = (int(carrier), 1)
    for mark in MARKS:
        name = f"u{ord(mark):04x}"
        tp = int(mark in target[i] and mark in actual[i] and i == top["carrier"] and not abstain)
        scores[name + "_precision"] = (tp, int(mark in actual[i]))
        scores[name + "_recall"] = (tp, int(mark in target[i]))
    for stem in (False, True):
        for marked in (False, True):
            tag = ("_internal" if stem else "") + ("_marked" if marked else "")
            errors = [t != a for j, (t, a) in enumerate(zip(target, actual, strict=True))
                      if (not stem or j != i) and (not marked or t)]
            scores["der" + tag] = (sum(errors), len(errors))
            scores["wer" + tag] = (int(any(errors)), int(bool(errors)))
    if editor:
        for key in GRAMMAR:
            correct = answer[key] == top[key] and not abstain
            scores[key] = (int(correct), 1)
            if key in {"state", "role"}:
                for code in {answer[key], top[key]}:
                    scores[f"{key}:{code}"] = (2 * int(correct),
                        int(code == answer[key]) + int(code == top[key]))
    return scores


def score(corpus, gold, candidate, baseline, critical, surface, context):
    require(gold and gold.keys() == candidate.keys() == baseline.keys(), "missing or extra predictions")
    require(set(critical) == set(MIN_SENTENCES), "missing critical register")
    for codes in critical.values():
        require(isinstance(codes, list) and codes and len(set(map(label, codes))) == len(codes),
                "invalid critical construction list")
    require(surface in SURFACES, "unknown surface")
    label(context)
    data = audit(corpus)
    failures = list(data["failures"])
    seen, independent, constructions = set(), defaultdict(set), Counter()
    groups = defaultdict(lambda: defaultdict(lambda: (Counts(), Counts())))
    slices = defaultdict(lambda: (Counts(), Counts()))
    totals = Counts()
    witness_spans = set()
    for key, row in gold.items():
        sentence = corpus[row["sentence"]]
        start, end = row["span"]
        require(type(start) is type(end) is int and 0 <= start < end <= len(sentence["text"]),
                "invalid occurrence range")
        occurrence = (sentence["id"], start, end)
        require(occurrence not in seen, "duplicate occurrence")
        seen.add(occurrence)
        source = sentence["text"][start:end]
        split, register, doc = sentence["split"], sentence["register"], sentence["doc"]
        require(split in EVALUATED and register in MIN_SENTENCES, "expected an evaluation sentence")
        pair = [evaluate(row, rows[key], source, surface) for rows in (candidate, baseline)]
        scores = pair[0]
        ref = row["witness"]
        if surface == "editor" and ref and "span" in ref:
            left, right = ref["span"]
            require(left <= start < end <= right <= len(sentence["text"]), "witness outside source")
            anchor = (sentence["id"], left, right, ref["source"], ref["locator"], ref["argument"])
            require(anchor not in witness_spans, "duplicate witness target")
            witness_spans.add(anchor)
        totals.add(scores)
        construction = label(row["construction"])
        if split == "blind":
            constructions[register, construction] += 1
            targets = []
            if "carrier" in scores:
                targets.append(register)
                independent[register].add(sentence["id"])
            if "ambiguous_top3" in scores:
                targets.append("ambiguity")
            if "match_partial" in scores:
                targets.append("partial")
            for target in targets:
                for bucket, observations in zip(groups[target][doc], pair, strict=True):
                    bucket.add(observations)

        size = len(clusters(source))
        dimensions = dict(register=register, construction=construction,
                          length="1-3" if size <= 3 else "4-7" if size <= 7 else "8+",
                          oov=row["oov"], partial=any(c in MARKS for c in source),
                          final=f"u{ord(clusters(source)[-1][0]):04x}", surface=surface, context=context)
        if split == "challenge":
            dimensions["variant"] = sentence["variant"]
        for axis, value in dimensions.items():
            for bucket, observations in zip(slices[f"{split}/{axis}/{value}"], pair, strict=True):
                bucket.add(observations)
    expected = {(s["id"], *match.span()) for s in corpus.values() if s["split"] in EVALUATED
                for match in WORD.finditer(s["text"])}
    require(seen == expected, "missing or misaligned Arabic occurrence")
    for register, minimum in MIN_SENTENCES.items():
        if len(independent[register]) < minimum:
            failures.append("sparse:unambiguous:" + register)
        for code in critical[register]:
            if constructions[register, code] < 100:
                failures.append(f"sparse:{register}:{code}")
    for key in ("mandatory_error", "unsafe_certainty", "false_attribution"):
        if totals.n[key]:
            failures.append(key)
    if not totals.d["required_uncertainty"]:
        failures.append("missing:unresolved")
    if not totals.d["mandatory_error"]:
        failures.append("missing:mandatory")
    if surface == "editor":
        for kind in ("outside", "verified", "conflict", "unavailable"):
            if not totals.d["match_" + kind]:
                failures.append("missing:" + kind)
    comparisons = {}
    required = [*MIN_SENTENCES, "ambiguity"]
    if surface == "editor":
        required.append("partial")
    for group in required:
        if not groups[group]:
            failures.append("missing:" + group)
            continue
        comparisons[group] = compare(group, surface, groups[group])
        failures.extend(group + ":" + f for f in comparisons[group]["failures"])
    breakdown = {k: dict(candidate=a.report(), baseline=b.report()) for k, (a, b) in slices.items()}
    means = defaultdict(lambda: defaultdict(list))
    for key, systems in breakdown.items():
        axis = key.rsplit("/", 1)[0]
        for name, system in systems.items():
            for metric, rate in system["rates"].items():
                if rate is not None:
                    means[axis + "/" + name][metric].append(rate)
    macro = {k: {m: dict(rate=sum(v) / len(v), strata=len(v)) for m, v in metrics.items()}
             for k, metrics in means.items()}
    return dict(schema=1, surface=surface, context=context, data=data, comparisons=comparisons,
                slices=breakdown, macro=macro, failures=failures)


def main():
    from quality_stats import DRAWS, SEED

    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("corpus", "gold", "candidate", "baseline", "critical"):
        parser.add_argument("--" + name, required=True, type=Path)
    parser.add_argument("--surface", required=True, choices=SURFACES)
    parser.add_argument("--context", required=True)
    args = parser.parse_args()
    files = {k: v for k, v in vars(args).items() if isinstance(v, Path)}
    hashes = {k: digest(v) for k, v in files.items()}
    require(not args.baseline.samefile(args.candidate), "baseline and candidate must be separate")
    report = score(indexed(args.corpus), indexed(args.gold), indexed(args.candidate), indexed(args.baseline),
                   decode(args.critical.read_text(encoding="utf-8")), args.surface, args.context)
    require(hashes == {k: digest(v) for k, v in files.items()}, "inputs changed during scoring")
    return report | dict(sha256=hashes, seed=SEED, draws=DRAWS)


if __name__ == "__main__":
    sys.exit(run(main))
