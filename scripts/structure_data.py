"""Prepare the training split only of UD Arabic PADT r2.17 for local study.

No unvocalized data or labels enter the app. This is distinct from
measure_padt.py, which evaluates the official dev and test partitions.
"""
from collections import Counter
from hashlib import sha256
from pathlib import Path
import numpy as np

from measure_padt import ARABIC, fields
from scorer import LETTERS

TRAIN_SHA = "f0b56962b340f5325bb5d293f47717522e706112c19029e82c225355c6d65e85"
CLASSES = ("other", "NOUN", "ADJ", "PROPN", "NUM", "Perf", "Imp", "PRON", "ADP", "DET",
           "PART", "CCONJ", "SCONJ", "ADV")
RELATIONS = ("other", "nsubj", "nsubj:pass", "obj", "amod", "nmod", "obl", "conj", "root",
             "det", "case", "advmod")
STATES = ("other", "Nom", "Acc", "Gen", "Ind", "Sub", "Jus")
COUNTS = (len(CLASSES), len(RELATIONS), len(STATES), 17)
CODES = {letter: i+1 for i, letter in enumerate(LETTERS)}
MAX_WORDS = 32


def relation_weights(labels, balance):
    """Balance subject subtypes on the training partition only."""
    weights = [1.] * len(RELATIONS)
    if balance:
        active = int(np.count_nonzero(labels == RELATIONS.index("nsubj")))
        deputy = int(np.count_nonzero(labels == RELATIONS.index("nsubj:pass")))
        if not active or not deputy:
            raise ValueError("Expected both active and passive subjects")
        weights[RELATIONS.index("nsubj:pass")] = min(16., max(1., active/deputy))
    return weights


def passive_counts(truth, prediction):
    if truth.shape != prediction.shape:
        raise ValueError("Misaligned voice predictions")
    label = RELATIONS.index("nsubj:pass")
    targets, guesses = truth == label, (truth >= 0) & (prediction == label)
    return np.array([(targets & guesses).sum(), targets.sum(), guesses.sum()], dtype=np.int64)


def vector(token):
    codes = [CODES[c] for c in token]
    h = 0
    for c in codes:
        h = (h*37 + c) % 16383
    return (codes[:8] + [0]*8)[:8] + (codes[::-1][:8] + [0]*8)[:8] + [h+1]


def surface(block):
    forms, parts = [], {}
    last = stop = 0
    for line in block.splitlines():
        if not line or line.startswith("#"):
            continue
        cells = line.split("\t")
        if len(cells) != 10:
            raise ValueError("Malformed data")
        idx, word = cells[:2]
        if "." in idx:
            continue
        if "-" in idx:
            start, stop = map(int, idx.split("-"))
            if start != last+1 or stop <= start:
                raise ValueError("Incomplete multiword group")
            forms.append((word, []))
            continue
        last += 1
        if int(idx) != last:
            raise ValueError("Invalid source index")
        if last > stop:
            forms.append((word, []))
        forms[-1][1].append(cells)
        parts[last] = len(forms) - 1
    if last < stop:
        raise ValueError("Unfinished multiword group")
    return forms, parts


def index(values, item):
    return values.index(item) if item in values else 0


def annotation(rows, parts, i, start, end):
    # A fused preposition or possessive pronoun does not carry its noun's
    # case. Use a lexical host only when exactly one is annotated.
    if len(rows) > 1:
        rows = [r for r in rows if r[3] in ("NOUN", "ADJ", "PROPN", "NUM", "VERB", "AUX")]
    if len(rows) != 1:
        return [-1]*4
    row = rows[0]
    tags, pos, dep = fields(row[5]), row[3], row[7]
    head = parts.get(int(row[6])) if row[6].isdigit() else None
    state = "other"
    if pos in ("NOUN", "ADJ", "PROPN", "NUM"):
        state = tags.get("Case")
    if pos in ("VERB", "AUX"):
        pos = tags.get("Aspect")
        if pos == "Imp":
            state = tags.get("Mood")
    if dep.startswith("obl:"):
        dep = "obl"
    link = 0
    if head is not None and start <= head < end and 0 < abs(head-i) <= 8:
        link = i-head if head < i else 8+head-i
    return [index(CLASSES, pos), index(RELATIONS, dep), index(STATES, state), link]


def examples(block):
    forms, parts = surface(block)
    start = 0
    while start < len(forms):
        end = start
        while (end < len(forms) and end-start < MAX_WORDS and ARABIC.fullmatch(forms[end][0])
               and len(forms[end][0]) <= 32):
            end += 1
        if end == start:
            start += 1
            continue
        yield [vector(forms[i][0]) + annotation(forms[i][1], parts, i, start, end) for i in range(start, end)]
        start = end


def prepare(file):
    raw = Path(file).read_bytes()
    if sha256(raw).hexdigest() != TRAIN_SHA:
        raise ValueError("Expected only the original Arabic PADT r2.17 training split")
    sets = ([], [])
    counts = Counter()
    for block in raw.decode("utf-8-sig").strip().split("\n\n"):
        forms, _ = surface(block)
        key = " ".join(w for w, _ in forms)
        reserved = int.from_bytes(sha256(key.encode()).digest()[:4], "little") % 12 == 0
        counts["reserved" if reserved else "fit"] += 1
        for row in examples(block):
            if not any(w[17] >= 0 for w in row):
                continue
            sets[int(reserved)].append(row + [[0]*17 + [-1]*4]*(MAX_WORDS-len(row)))
    if sum(counts.values()) != 6075 or not all(sets):
        raise ValueError("Missing PADT training sentences")
    return [np.array(rows, dtype=np.int32) for rows in sets], counts
