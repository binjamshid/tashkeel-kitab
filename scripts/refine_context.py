#!/usr/bin/env python3
"""Learn contextual backoff rules for the standalone Tashkeel font.

Only the trainer needs NumPy and scikit-learn. A port contains the resulting
OpenType lookups and uses the destination face's native shaping.
"""

import argparse
import json
from array import array
from collections import Counter, defaultdict
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from build_font import DIAC_CLASSES
from case_grammar import classify, context_tag, lexicon
from fontTools.ttLib import TTFont
from port_font import KITAB_SHA, ROOT, SOURCE_SHA, load_case_model
from sequence_grammar import SEQUENCE_SHA, index_sequence, lexical_readings, vocabulary
from sklearn.cluster import KMeans
from threadpoolctl import threadpool_limits
from train_context import KEEP, examples, protect_verses, verse_rows

# Some large corpora normalize these tokens to a single reading regardless
# of context. Keep their disambiguation in the grammatical and lexical passes.
PARTICLES = frozenset(KEEP) | {"إن", "أن", "وإن", "وأن", "فإن", "فأن", "لكن", "أم", "إلا", "كل", "بعض", "هم"}


# Word boundaries have ID zero. They never participate in a learned n-gram.
def encode(rows):
    vocabulary_ids = {"": 0}
    readings = {(): 0}
    has_gold = False
    ids, gold, baseline = array("I"), array("I"), array("I")
    for row in rows:
        for word, expected, predicted in row:
            has_gold = has_gold or any(expected)
            ids.append(vocabulary_ids.setdefault(word, len(vocabulary_ids)))
            gold.append(readings.setdefault(expected, len(readings)))
            baseline.append(readings.setdefault(predicted, len(readings)))
        ids.append(0)
        gold.append(0)
        baseline.append(0)
    if len(vocabulary_ids) < 2 or not has_gold:
        raise ValueError("Expected vocalized training text")
    values = np.stack([np.frombuffer(field, dtype=np.uint32) for field in (ids, gold, baseline)])
    return values, list(vocabulary_ids), list(readings)


def histogram(word_ids, values, word_count, width):
    bins = np.bincount(word_ids.astype(np.int64) * width + values, minlength=word_count * width)
    return bins.reshape(word_count, width).astype(np.float32)


def distribution(counts, prior=2):
    return counts / (counts.sum(axis=1, keepdims=True) + prior)


def contexts(data, words, endings, governors):
    """Group spellings by their endings and the case distributions they govern."""
    ids, gold, _ = data
    n = len(words)
    counts = np.bincount(ids, minlength=n)
    base = lexicon(governors)
    kinds = [classify(w, base).kind for w in words]
    codes = {}
    tags = np.array([codes.setdefault(context_tag(k), len(codes)) for k in kinds])
    definite = np.array([w.startswith(("ال", "وال", "فال")) for w in words])
    # Group doubled and undoubled occurrences only for estimating the role.
    bare = np.array([DIAC_CLASSES.index(m.replace("ّ", "").replace("ٰ", "")) for m in DIAC_CLASSES])
    cases = bare[endings[gold]]
    left, right = np.roll(ids, 1), np.roll(ids, -1)
    prev_case, next_case = np.roll(cases, 1), np.roll(cases, -1)
    before_al = definite[right]
    after_al = definite[left]
    after_prep = np.array([kind in ("prep", "attached_prep", "comparative") for kind in kinds])[left]
    features = np.column_stack(
        [
            1.3 * distribution(histogram(ids, cases, n, 9)),
            distribution(histogram(ids, prev_case, n, 9)),
            1.25 * distribution(histogram(ids, next_case, n, 9)),
            0.8 * distribution(histogram(ids, tags[left], n, len(codes))),
            0.8 * distribution(histogram(ids, tags[right], n, len(codes))),
            1.35 * distribution(histogram(ids[before_al], next_case[before_al], n, 9), 3),
            0.6 * distribution(histogram(ids[after_al], cases[after_al], n, 9)),
            0.6 * distribution(histogram(ids[after_prep], cases[after_prep], n, 9)),
            0.7 * definite,
            0.35 * np.array([w.endswith("ة") for w in words]),
            0.4 * np.array([w.endswith(("ه", "ها", "هن", "هم", "نا", "هما", "كم")) for w in words]),
            0.23 * np.array([w.startswith(("و", "ف")) for w in words]),
            0.2 * np.array([w.endswith(("ون", "ين", "ان")) for w in words]),
            0.14 * np.array([w.startswith(("ي", "ت", "أ", "ن")) for w in words]),
            0.4
            * np.array(
                [
                    k in ("prep", "kana", "inna", "verb", "transitive", "verbal_noun", "nom_cue", "acc_cue")
                    for k in kinds
                ]
            ),
            0.27 * np.array([k in ("adj", "indef_adj") for k in kinds]),
            np.log1p(counts) / 45,
        ]
    ).astype(np.float32)
    # The coarse classes live on word separators and can be read by a
    # lexical rule from either side. Bound their cross-product in the font.
    frequent = counts >= 12
    frequent[0] = False
    if frequent.sum() < 80:
        raise ValueError("Need at least 80 spellings with 12 or more training examples")
    # A fixed seed does not fix the reduction order used for parallel
    # centroids. Even one class change can alter every downstream lookup.
    # Limit numerical reductions here, leaving corpus shaping parallel.
    with threadpool_limits(limits=1):
        fine = KMeans(n_clusters=80, random_state=123, n_init=3, max_iter=60)
        fine.fit(features[frequent], sample_weight=counts[frequent] ** 0.48)
        labels = np.zeros(n, dtype=np.int32)
        labels[frequent] = fine.predict(features[frequent]) + 1
        weights = np.bincount(labels[frequent], weights=counts[frequent], minlength=81)[1:]
        broader = KMeans(n_clusters=32, random_state=123, n_init=4, max_iter=60)
        broader.fit(fine.cluster_centers_, sample_weight=weights**0.5)
    coarse = [0, *(int(k) + 1 for k in broader.labels_)]
    for i, word in enumerate(words):
        if len(word) < 2:
            labels[i] = 0
        elif word in PARTICLES and labels[i]:
            # Give frequent function words a separate signal for their
            # neighbours but never overwrite the source's sandhi conventions.
            coarse.append(coarse[labels[i]])
            labels[i] = len(coarse) - 1
    return labels, coarse


def learn_roles(data, labels, endings, eligible):
    """Retain only transitions that improve on the existing shaped baseline."""
    ids, gold, base = data
    tokens = labels[ids]
    truth = endings[gold]
    old = endings[base]
    left = np.roll(tokens, 1)
    far = np.roll(tokens, 2)
    right = np.roll(tokens, -1)
    patterns = []
    # Most specific first. Longer histories need more support.
    for history, future, minimum, fraction in (
        ((far, left), (right,), 8, 0.68),
        ((left,), (right,), 8, 0.66),
        ((far, left), (), 9, 0.66),
        ((left,), (), 13, 0.64),
    ):
        # Pack each bounded context into a sparse key. Never allocate a
        # dense table for all possible four-token sequences.
        parts = [*history, tokens, *future]
        valid = eligible[ids] & (tokens != 0)
        packed = np.zeros(len(ids), dtype=np.int64)
        for column in parts:
            valid &= column != 0
            packed = packed * 256 + column
        order = np.argsort(packed[valid], kind="stable")
        keys = packed[valid][order]
        if not len(keys):
            continue
        marks = truth[valid][order]
        prior = old[valid][order]
        starts = np.r_[0, np.flatnonzero(np.diff(keys)) + 1]
        support = np.diff(np.r_[starts, len(keys)])
        correct = np.add.reduceat((marks == prior).astype(np.int32), starts)
        votes = np.zeros_like(correct)
        winners = np.zeros_like(correct)
        for k in (1, 2, 3, 4, 5, 6, 11, 12, 13, 14, 15, 16):
            tally = np.add.reduceat((marks == k).astype(np.int32), starts)
            winners[tally > votes] = k
            np.maximum(votes, tally, out=votes)
        accept = (
            (support >= minimum)
            & (votes >= fraction * support)
            & (votes - correct >= np.maximum(3, 0.07 * support))
        )
        for key, mark in zip(keys[starts[accept]], winners[accept], strict=True):
            span = list(int(key).to_bytes(len(parts), "big"))
            p = len(history)
            patterns.append((span[:p], span[p], span[p + 1 :], DIAC_CLASSES[mark]))
    return patterns


def learn_readings(data, words, readings, coarse_ids, eligible):
    """Learn two-sided and single-sided corrections to individual letter positions."""
    ids, gold, base = data
    counts = np.bincount(ids)
    context = coarse_ids[ids]
    relevant = eligible[ids] & (counts[ids] >= 5)
    for mode, minimum, required, min_gain in (
        ("pair_left", 7, 0.87, 5),
        ("pair_right", 7, 0.87, 5),
        ("both", 5, 0.65, 3),
        ("left", 6, 0.63, 3),
        ("right", 8, 0.75, 3),
        ("stem", 17, 0.91, 9),
    ):
        exact = mode.startswith("pair")
        source = ids if exact else context
        left = np.roll(source, 1) if mode in ("left", "both", "pair_left") else None
        right = np.roll(source, -1) if mode in ("right", "both", "pair_right") else None
        active = relevant.copy()
        if left is not None:
            active &= left != 0
        if right is not None:
            active &= right != 0
        keys = ids[active].astype(np.int64)
        for neighbour in (left, right):
            if neighbour is not None:
                keys = keys * len(words) + neighbour[active]
        order = np.argsort(keys, kind="stable")
        keys = keys[order]
        if not len(keys):
            continue
        observed = gold[active][order]
        original = base[active][order]
        starts = np.r_[0, np.flatnonzero(np.diff(keys)) + 1, len(keys)]
        for bucket in np.flatnonzero(np.diff(starts) >= minimum):
            a, b = starts[bucket : bucket + 2]
            word_id = int(keys[a])
            left_id = right_id = 0
            if right is not None:
                word_id, right_id = divmod(word_id, len(words))
            if left is not None:
                word_id, left_id = divmod(word_id, len(words))
            word = words[word_id]
            hist = Counter(zip(observed[a:b], original[a:b], strict=True))
            changed = []
            for i, letter in enumerate(word):
                if letter in "اىآإ":
                    continue
                totals = Counter()
                hits = 0
                for (expected, baseline), count in hist.items():
                    mark = readings[expected][i]
                    old = readings[baseline][i]
                    if "ٰ" in old:
                        break
                    totals[mark] += count
                    hits += count * (mark == old)
                else:
                    mark, votes = totals.most_common(1)[0]
                    confidence = required if i == len(word) - 1 else max(required, 0.84)
                    if mode == "stem" and i == len(word) - 1:
                        continue
                    if (not mark and letter not in "وي") or (i == len(word) - 1 and mark == "ْ"):
                        continue
                    if votes >= confidence * (b - a) and votes - hits >= max(min_gain, 0.08 * (b - a)):
                        changed.append((i, mark))
            if changed:
                if exact:
                    yield (word, words[left_id], words[right_id], changed)
                else:
                    yield (word, left_id, right_id, changed)


def pronoun_readings(data, words, readings):
    """Identify enclitic ه from attested stem/ending pairs and related forms."""
    ids, gold, _ = data
    counts = np.bincount(ids)
    frequency = dict(zip(words, counts, strict=True))
    possible = np.array(
        [
            len(w) >= 3
            and w.endswith("ه")
            and not w.startswith(("ال", "وال", "فال", "بال", "كال", "لل"))
            and not w.endswith(("الله", "لله", "إله", "وجه", "شبه", "فقه", "فقيه", "أوجه", "اتجاه"))
            for w in words
        ]
    )
    active = possible[ids] & (counts[ids] >= 6)
    evidence = defaultdict(Counter)
    for index, reading in zip(ids[active], gold[active], strict=True):
        word, marks = words[index], readings[reading]
        stem = marks[-2].replace("ّ", "")
        if stem == "ِ" or (word[-2] == "ي" and stem in ("", "ْ")):
            expected = "ِ"
        elif stem in ("َ", "ُ", "ْ") or (not stem and word[-2] in "او"):
            expected = "ُ"
        else:
            continue
        if marks[-1] == expected:
            evidence[word][marks[-2], expected] += 1
    result = {}
    for word, histogram in evidence.items():
        n = frequency[word]
        if sum(histogram.values()) < 0.96 * n:
            continue
        alternatives = sum(frequency.get(word[:-1] + suffix, 0) for suffix in ("ها", "هم", "هما", "نا"))
        variants = Counter({a: k for (a, b), k in histogram.items() if b == "ُ"})
        if (not variants or sum(variants.values()) == sum(histogram.values())) and (
            alternatives < 5 or n < 10
        ):
            continue
        stem, votes = variants.most_common(1)[0] if variants else ("", 0)
        result[word] = stem.replace("ّ", "") if votes >= 0.65 * sum(variants.values()) else ""
    return result


def learn(rows, model):
    data, words, readings = encode(rows)
    endings = np.array([DIAC_CLASSES.index(r[-1]) if r else 0 for r in readings], np.int8)
    labels, coarse = contexts(data, words, endings, model["governors"])
    eligible = np.array([len(word) > 1 and word not in PARTICLES and word[-1] not in "اىآ" for word in words])
    print(
        f"Measured {np.count_nonzero(data[0]):,} words, classified {np.count_nonzero(labels):,} forms",
        flush=True,
    )
    roles = learn_roles(data, labels, endings, eligible)
    print(f"Learned {len(roles):,} grammatical transitions", flush=True)
    changes = []
    phrases = []
    for row in learn_readings(data, words, readings, np.array(coarse)[labels], eligible):
        if isinstance(row[1], str):
            phrases.append(row)
        else:
            changes.append(row)
    print(f"Learned {len(changes):,} readings and {len(phrases):,} collocations", flush=True)
    return {
        "grammar": SEQUENCE_SHA,
        "pronouns": pronoun_readings(data, words, readings),
        "labels": {word: int(tag) for word, tag in zip(words, labels, strict=True) if tag},
        "coarse": coarse,
        "roles": roles,
        "readings": changes,
        "phrases": phrases,
    }


def supported_roles(roles):
    # A single preceding class does not establish whether a noun is bound
    # in a construct. Require both history slots before introducing tanwin
    # from a class-only estimate. Lexical and explicit evidence remain intact.
    return [rule for rule in roles if len(rule[0]) >= 2 or not set(rule[-1]).intersection("ًٌٍ")]


def refine(model, sequence, verses):
    sequence = {**sequence, "roles": supported_roles(sequence["roles"])}
    words = vocabulary(model["governors"])
    changes = list(model["changes"]) + list(sequence.get("phrases", ())) + list(lexical_readings())
    guards = protect_verses(verses, words, changes, sequence=index_sequence(sequence))
    return {**model, "guards": guards, "sequence": sequence}


def verify_prior(path, prior):
    """Support legacy names and verified numeric ports without trusting family names."""
    with TTFont(path) as ref:
        order = ref.getGlyphOrder()
        if "tashkeel.port.case.space" in order and not any(
                glyph.startswith("tashkeel.port.case.seq.") for glyph in order):
            return
        manifest = json.loads(path.with_suffix(".json").read_text(encoding="utf-8"))
        source = (ROOT / "base/Kitab-Regular.woff2").read_bytes()
        with TTFont(ROOT / "base/Kitab-Regular.woff2") as base:
            native = base.getGlyphOrder()
            same_mapping = ref.getBestCmap() == base.getBestCmap() and order[:len(native)] == native
        extra = order[len(native):]
        checks = manifest.get("checks", {}).get(path.name, {})
        if not (manifest.get("schema") == 1 and manifest.get("outcome") == "verified"
                and manifest.get("source_sha256") == KITAB_SHA == sha256(source).hexdigest()
                and manifest.get("case_sha256") == sha256(prior.read_bytes()).hexdigest()
                and manifest.get("prediction_sha256") == SOURCE_SHA
                and manifest.get("outputs", {}).get(path.name) == sha256(path.read_bytes()).hexdigest()
                and checks.get("predictions", 0) > 0 and checks.get("native", 0) > 0
                and same_mapping and extra
                and all(glyph == f"tashkeel.port.{i}" for i, glyph in enumerate(extra))):
            raise ValueError("Unverified contextual Kitab prior or mismatched artifact manifest")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prior", type=Path, required=True)
    parser.add_argument("--reference-font", type=Path, required=True)
    parser.add_argument("--train", nargs="+", type=Path, required=True)
    parser.add_argument("--verses", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1 or args.output.resolve() in {
        p.resolve() for p in [args.verses, args.prior, args.reference_font, *args.train]
    }:
        parser.error("Choose a positive job count and separate output file")
    model = load_case_model(args.prior)
    if "sequence" in model:
        parser.error("Use the initial context model as the prior")
    try:
        verify_prior(args.reference_font, args.prior)
    except (OSError, ValueError, KeyError) as exc:
        parser.error(f"Build the matching prior with base/Kitab-Regular.woff2: {exc}")
    verses = verse_rows(args.verses)
    sequence = learn(examples(args.train, args.jobs, reference_font=args.reference_font), model)
    result = refine(model, sequence, verses)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.output.parent) as tmp:
        out = Path(tmp) / args.output.name
        out.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        out.replace(args.output)


if __name__ == "__main__":
    main()
