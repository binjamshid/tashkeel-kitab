#!/usr/bin/env python3
"""Train sparse corrections to the bundled OpenType model using local Arabic corpora."""

import argparse
import json
import re
from array import array
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
from itertools import islice
from pathlib import Path
from tempfile import TemporaryDirectory

import uharfbuzz as hb
from build_font import ARABIC_LETTERS, WORD_RE
from case_grammar import (
    GRAMMAR_SHA,
    SOURCE_SHA,
    classify,
    context_tag,
    contextual_readings,
    infer_endings,
    lexicon,
)
from eval_font import parse_segment, shape_to_diacritized
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[1]
SOURCE_FONT = ROOT / "dist/TashkeelKitab.ttf"
VERSE_SHA = "1879cf5a4271e0d0c6da082b071ef81eb5b51ce7f6f31e21ff3e6ff5da7bed6d"
# Learning a spelling convention for these particles would erase vowels used
# to resolve consonant clusters or the dagger alif in the original font.
KEEP = [
    "أو", "إذ", "التي", "الذي", "الله", "ذلك", "عليه", "عن", "فعن", "فمن",
    "قد", "كأن", "لكن", "من", "هؤلاء", "هذا", "هذه", "هل", "وعن", "وقد",
    "ومن",
]
BOUNDARY = re.compile(rf"[^{ARABIC_LETTERS}ً-ْٰ \t]+")


def training_lines(path):
    with path.open(encoding="utf-8-sig") as source:
        for line in source:
            if path.suffix == ".jsonl":
                text = json.loads(line)["text"]
                for segment in BOUNDARY.split(text):
                    tokens = [m.group() for m in WORD_RE.finditer(segment)]
                    if len(tokens) >= 2:
                        for start in range(0, len(tokens), 64):
                            yield " ".join(tokens[start : start + 64])
            else:
                yield from line.split(" | ")


def init_worker(source=SOURCE_FONT):
    global reference, glyphs
    reference = hb.Font(hb.Face(source.read_bytes()))
    with TTFont(source) as font:
        glyphs = font.getGlyphOrder()


def predict(line):
    plain, gold = parse_segment(line)
    if not plain:
        return []
    result = shape_to_diacritized(reference, glyphs, plain)
    text, predictions = parse_segment(result)
    if text != plain:
        raise ValueError("Reference shaping changed the base letters")
    return [(word, marks, predicted) for (word, marks), (_, predicted) in zip(gold, predictions, strict=True)]


def examples(paths, jobs, *, reference_font=SOURCE_FONT):
    with ProcessPoolExecutor(jobs, initializer=init_worker, initargs=(reference_font,)) as pool:
        for path in paths:
            lines = iter(training_lines(path))
            while batch := list(islice(lines, 5000)):
                yield from pool.map(predict, batch, chunksize=100)


def collect(rows):
    # Compact word IDs keep the two passes bounded even for millions of words.
    words = {"": 0}
    readings = {}
    pairs = Counter()
    counts = Counter()
    ids = array("I")
    forms = array("I")
    for row in rows:
        previous = 0
        for word, gold, prediction in row:
            word_id = words.setdefault(word, len(words))
            form_id = readings.setdefault((gold, prediction), len(readings))
            ids.append(word_id)
            forms.append(form_id)
            counts[word_id] += 1
            if previous:
                pairs[previous, word_id] += 1
            previous = word_id
        ids.append(0)
        forms.append(0)
    if not counts or not any(any(gold) for gold, _ in readings):
        raise ValueError("Training requires vocalized Arabic text")
    vocabulary = list(words)
    observed = list(readings)
    initial = lexicon()
    tags = [classify(w, initial) for w in vocabulary]
    categories = [context_tag(t.kind) for t in tags]
    evidence = defaultdict(Counter)
    governors = defaultdict(Counter)
    for i, current in enumerate(ids):
        if not current:
            continue
        word = vocabulary[current]
        left, right = ids[i - 1], ids[i + 1]
        pair = observed[forms[i]]
        if left and categories[current] == "al" and not tags[current].plural_at:
            ending = pair[0][-1].replace("ّ", "")
            if ending in ("ُ", "ِ", "َ"):
                governors[vocabulary[left]][ending] += 1
        if word in KEEP or len(word) < 2 or counts[current] < 3:
            continue
        if counts[current] >= 16:
            evidence[word, "", ""][pair] += 1
        if left and pairs[left, current] >= 3:
            evidence[word, vocabulary[left], ""][pair] += 1
        if right and pairs[current, right] >= 3:
            evidence[word, "", vocabulary[right]][pair] += 1
        if counts[current] >= 30:
            if left and categories[left]:
                evidence[word, ":" + categories[left], ""][pair] += 1
            if right and categories[right]:
                evidence[word, "", ":" + categories[right]][pair] += 1
    return evidence, governors


def corrections(evidence):
    # Demand a larger margin from rules which see less context. Store only the
    # positions where the majority reading beats the original on training data.
    for (word, left, right), observations in sorted(evidence.items()):
        if not (left or right):
            minimum, confidence, improvement = 16, 0.89, 8
        elif (left or right).startswith(":"):
            minimum, confidence, improvement = 8, 0.80, 4
        else:
            minimum, confidence, improvement = 3, 0.80, 3
        n = sum(observations.values())
        if n < minimum:
            continue
        changes = []
        for i, letter in enumerate(word):
            if letter in "اىآإ":
                continue
            counts = Counter()
            baseline = 0
            for (gold, previous), count in observations.items():
                counts[gold[i]] += count
                if previous[i] == gold[i]:
                    baseline += count
            mark, correct = counts.most_common(1)[0]
            if any("ٰ" in previous[i] for _, previous in observations):
                continue
            if not mark and letter not in "يو":
                continue
            if mark == "ْ" and i == len(word) - 1 and letter == "ت":
                continue
            if i == len(word) - 2 and word.endswith(("ى", "ا")) and mark == "ً":
                continue
            if word in ("إن", "وإن", "فإن") and left:
                continue
            if correct >= confidence * n and correct - baseline >= max(improvement, 0.10 * n):
                changes.append((i, mark))
        if changes:
            yield word, left, right, changes


def infer_classes(observations, evidence):
    result = {}
    words = lexicon()
    for word, counts in observations.items():
        if len(word) < 2 or word in words:
            continue
        kind = classify(word, words).kind
        n = sum(counts.values())
        mark, count = counts.most_common(1)[0]
        if kind != "other":
            continue
        if (n >= 10 and count >= 0.81 * n or n >= 6 and count == n) and mark != "ِ":
            result[word] = "nom_cue" if mark == "ُ" else "acc_cue"
        # Productive construct heads govern a genitive complement, but can
        # themselves appear in different cases.
        elif mark == "ِ" and n >= 15 and count >= 0.86 * n and not word.startswith("ال"):
            if word[0] in "وبلفك" or word[-1] in "اىيوهك":
                continue
            examples = evidence.get((word, "", ""), {})
            total = sum(examples.values())
            short_vowels = sum(k for (gold, _), k in examples.items() if gold[-1] in ("ُ", "َ", "ِ"))
            if total and n >= 0.14 * total and short_vowels >= 0.7 * total:
                result[word] = "noun"
    # Adjectives can copy the case of the preceding definite noun. Require
    # evidence of more than one case to avoid tagging frozen expressions.
    for (word, left, right), samples in evidence.items():
        if left != ":al" or right or not word.startswith("ال") or word in words:
            continue
        if word.endswith(("ين", "ون", "ان", "ى", "ا", "ات")):
            continue
        n = sum(samples.values())
        if n < max(12, 0.5 * sum(evidence.get((word, "", ""), {}).values())):
            continue
        endings = Counter()
        doubled = 0
        for (gold, _), count in samples.items():
            endings[gold[-1].replace("ّ", "")] += count
            if "ّ" in gold[-1]:
                doubled += count
        if sum(endings[v] >= 2 for v in "َُِ") >= 2 and sum(endings[v] for v in "َُِ") >= 0.9 * n:
            result[word] = "adj_doubled" if doubled >= 0.8 * n else "adj"
    return result


def verse_rows(path):
    """Read Tanzil simple-plain (numbered text), excluding unnumbered headings."""
    rows = [row for row in path.read_text(encoding="utf-8-sig").splitlines() if row and row[0].isnumeric()]
    if sha256("\n".join(rows).encode()).hexdigest() != VERSE_SHA:
        raise ValueError("Expected the numbered Tanzil Simple Plain reference specified in the README")
    verses = []
    for row in rows:
        chapter, number, text = row.split("|")
        _, words = parse_segment(text)
        if number == "1" and chapter not in ("1", "9"):
            if [w for w, _ in words[:4]] != [w for w, _ in verses[0]]:
                raise ValueError("Missing chapter heading in the verse reference")
            words = words[4:]
        verses.append(words)
    if len(verses) != 6236 or sum(map(len, verses)) != 77800:
        raise ValueError("Expected 6,236 numbered verses and 77,800 words")
    return verses


# The pinned reference has two conflicting pairs at radius five. Radius six
# distinguishes every guarded occurrence. test_verse_context checks all rows.
WINDOW = 6


def context(tokens, i):
    return (tokens[i], " ".join(tokens[max(0, i - WINDOW) : i]), " ".join(tokens[i + 1 : i + WINDOW + 1]))


def protect_verses(verses, words, changes, *, sequence=None):
    """Reserve conflicting readings ahead of the new passes, never ahead of manual vowels."""
    index = defaultdict(list)
    for word, left, right, diff in changes:
        index[word, left, right].extend(diff)
    protected = {}
    if sequence:
        from sequence_grammar import lexical_context as category
    else:
        category = context_tag
    for verse in verses:
        tokens = [w for w, _ in verse]
        tags = [classify(w, words) for w in tokens]
        if sequence:
            from sequence_grammar import (
                resolve_conditionals,
                sequence_candidates,
                sequence_endings,
            )

            resolve_conditionals(tags)
            endings = sequence_endings(tags)
            proposed = list(sequence_candidates(tokens, sequence))
        else:
            endings = infer_endings(tags)
            proposed = [[] for _ in verse]
        for i, ((word, gold), ending) in enumerate(zip(verse, endings, strict=True)):
            if len(word) < 2:
                continue
            candidates = [(word, "", "")]
            if i:
                candidates.extend(
                    [(word, tokens[i - 1], ""), (word, ":" + category(tags[i - 1].kind), "")]
                )
            if i + 1 < len(tokens):
                candidates.extend(
                    [(word, "", tokens[i + 1]), (word, "", ":" + category(tags[i + 1].kind))]
                )
            if sequence and i >= 2:
                candidates.append((word, " ".join(tokens[i - 2 : i]), ""))
            changed = {p for key in candidates for p, d in index.get(key, ()) if d != gold[p]}
            changed.update(p for p, d in proposed[i] if d != gold[p])
            if ending and ending != gold[-1]:
                changed.add(len(word) - 1)
            if not changed:
                continue
            key = context(tokens, i)
            lock = protected.setdefault(key, {})
            for p in changed:
                if lock.setdefault(p, gold[p]) != gold[p]:
                    raise ValueError("Ambiguous verse protection window")
    # An opening or closing fragment can also occur mid-verse with a
    # different reading. Reserve that longer match before its shorter suffix.
    protect_overlaps(verses, protected)
    ordered = sorted(protected, key=lambda key: (-sum(len(side.split()) for side in key[1:]), key))
    return [(*key, sorted(protected[key].items())) for key in ordered]


def protect_overlaps(verses, protected):
    short = defaultdict(list)
    for (word, left, right), marks in protected.items():
        before, after = left.split(), right.split()
        if len(before) < WINDOW or len(after) < WINDOW:
            short[word].append((before, after, marks.copy()))
    for verse in verses:
        tokens = [word for word, _ in verse]
        for i, (word, gold) in enumerate(verse):
            for before, after, marks in short.get(word, ()):
                if (
                    tokens[max(0, i - len(before)) : i] != before
                    or tokens[i + 1 : i + 1 + len(after)] != after
                ):
                    continue
                key = context(tokens, i)
                for position, mark in marks.items():
                    if mark != gold[position]:
                        lock = protected.setdefault(key, {})
                        if lock.setdefault(position, gold[position]) != gold[position]:
                            raise ValueError("Conflicting readings in the same verse context")


def train(rows, verse_path, output):
    evidence, contexts = collect(rows)
    changes = {(word, left, right): dict(diff) for word, left, right, diff in corrections(evidence)}
    for word, left, right, marks in contextual_readings():
        changes.setdefault((word, left, right), {}).update(marks)
    changes = [(*key, sorted(marks.items())) for key, marks in sorted(changes.items())]
    governors = infer_classes(contexts, evidence)
    guards = protect_verses(verse_rows(verse_path), lexicon(governors), changes)
    result = {
        "source": SOURCE_SHA,
        "grammar": GRAMMAR_SHA,
        "governors": governors,
        "changes": changes,
        "guards": guards,
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as staging:
        model = Path(staging) / output.name
        model.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        model.replace(output)
    print(
        f"{len(governors)} learned word classes, {len(changes)} corrections, {len(guards)} verse safeguards"
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--train", nargs="+", type=Path, required=True)
    parser.add_argument("--verses", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("Use at least one worker")
    if args.output.resolve() in {p.resolve() for p in [args.verses, SOURCE_FONT, *args.train]}:
        parser.error("Output must be separate from training data and source fonts")
    try:
        verse_rows(args.verses)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    if sha256(SOURCE_FONT.read_bytes()).hexdigest() != SOURCE_SHA:
        parser.error("Training requires the v2 reference font")
    train(examples(args.train, args.jobs), args.verses, args.output)
