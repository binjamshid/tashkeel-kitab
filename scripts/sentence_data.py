"""Word-aligned character windows for the optional local sentence predictor."""

from collections import Counter
import numpy as np
from scorer import LETTERS, segments

CHAR_INDEX = {c: i + 1 for i, c in enumerate(LETTERS)}
WIDTH = 128


def encode(words):
    """Preserve word boundaries, including one-letter clitics. Zero is padding."""
    rows = []
    for bare, labels in words:
        if not bare or len(bare) != len(labels) or len(bare) > 32 or any(c > 14 for c in labels):
            raise ValueError("Invalid token")
        for i, (letter, label) in enumerate(zip(bare, labels, strict=True)):
            final = i == len(bare) - 1
            rows.append((CHAR_INDEX[letter] + 36 * (i == 0) + 72 * final, min(i + 1, 16),
                         min(len(bare) - i, 16), label))
    return rows


def windows(row, width=WIDTH):
    """Yield every label once. Never split a word across two examples."""
    start = total = 0
    for index, (word, _) in enumerate(row):
        if not 0 < len(word) <= width:
            raise ValueError("Word outside the window limit")
        if total + len(word) > width:
            yield row[start:index]
            start = index
            total = 0
        total += len(word)
    if total:
        yield row[start:]


def inference_windows(row, width=WIDTH, overlap=18):
    """Mirror ArabicSentence.predict. Extra left and right context owns no labels."""
    if not 0 <= overlap < width:
        raise ValueError("Invalid inference overlap")
    sizes = [len(word) for word, _ in row]
    if any(not 0 < n <= min(32, width) for n in sizes):
        raise ValueError("Invalid inference token")
    left = right = assigned = total = 0
    while assigned < len(row):
        while right < len(row) and total + sizes[right] <= width:
            total += sizes[right]
            right += 1
        if right <= assigned:
            raise ValueError("Context left no room for the active word")
        stop, borrowed = right, 0
        if right < len(row):
            while stop > assigned+1 and borrowed + sizes[stop-1] <= overlap:
                stop -= 1
                borrowed += sizes[stop]
        own = [assigned <= i < stop for i in range(left, right) for _ in range(sizes[i])]
        yield row[left:right], own
        assigned = stop
        keep, borrowed = assigned, 0
        while keep > left and borrowed + sizes[keep-1] <= overlap:
            keep -= 1
            borrowed += sizes[keep]
        while left < keep:
            total -= sizes[left]
            left += 1


def inference_arrays(path):
    records, owned = [], []
    expected = 0
    for row in segments(path, Counter()):
        expected += sum(len(word) for word, _ in row)
        for window, mask in inference_windows(row):
            data = encode(window)
            records.append(data + [(0, 0, 0, 0)] * (WIDTH-len(data)))
            owned.append(mask + [False] * (WIDTH-len(mask)))
    decisions = np.asarray(owned, dtype=bool)
    if not expected or decisions.sum() != expected:
        raise ValueError("Missing or duplicated window labels")
    return np.asarray(records, dtype=np.uint8), decisions


def arrays(path, *, train, limit=None):
    stats = Counter()
    blocks = []
    chunk = []
    for row in segments(path, stats, fit=train):
        for part in windows(row):
            sequence = encode(part)
            chunk.append(sequence + [(0, 0, 0, 0)] * (WIDTH - len(sequence)))
            stats["words"] += len(part)
            stats["letters"] += len(sequence)
            stats["marked"] += sum(bool(s[3]) for s in sequence)
            if len(chunk) == 1024:
                blocks.append(np.asarray(chunk, dtype=np.uint8))
                chunk.clear()
        if limit and stats["words"] >= limit:
            break
    if not stats["marked"]:
        raise ValueError("Missing vocalized data")
    if chunk:
        blocks.append(np.asarray(chunk, dtype=np.uint8))
    return np.concatenate(blocks), stats


def reserved_rows(training, prefix, destination, minimum):
    """Reproduce the held-out slice of a second register after a known prefix."""
    from scorer import MARKS, partition

    if not prefix.stat().st_size or not minimum > 0:
        raise ValueError("Invalid register or validation size")
    with training.open("rb") as stream:
        if stream.read(prefix.stat().st_size) != prefix.read_bytes():
            raise ValueError("Training prefix mismatch")
        count = 0
        with destination.open("x", encoding="utf-8") as out:
            for data in stream:
                line = data.decode("utf-8")
                bare = " ".join("".join(c for c in line if c not in MARKS).split())
                if partition(bare) == "reserved":
                    out.write(line)
                    count += len(line.split())
                if count >= minimum:
                    return count
    raise ValueError("Not enough reserved words in the second register")


def keyboard_index(records):
    """For each target, locate its first letter and up to two complete left words."""
    rows, ends = np.nonzero(records[..., 0] > 72)
    starts = np.zeros(len(rows), dtype=np.int32)
    focus = np.zeros_like(starts)
    starts[3:] = np.where(rows[3:] == rows[:-3], ends[:-3]+1, 0)
    focus[1:] = np.where(rows[1:] == rows[:-1], ends[:-1]+1, 0)
    return np.column_stack([rows, starts, focus, ends+1]).astype(np.int32)


def keyboard_windows(records, index, width):
    """Zero everything after the active composition, even in the last batch."""
    rows, left, start, stop = index.T
    if np.any(stop - left > width):
        raise ValueError("Keyboard example would be truncated")
    positions = left[:, None] + np.arange(width, dtype=np.int32)
    within = positions < stop[:, None]
    inputs = records[rows[:, None], np.where(within, positions, 0)]
    inputs[~within] = 0
    return inputs, within & (positions >= start[:, None])
