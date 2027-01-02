"""Independently check the context used for numbered verse safeguards."""
from collections import defaultdict
from pathlib import Path
import unittest

from train_context import context, verse_rows

REFERENCE = Path(__file__).resolve().parents[1] / "ios/Resources/tanzil-plain.txt"


class VerseContextTests(unittest.TestCase):
    def test_no_distinct_readings_share_a_guard_key(self):
        readings = defaultdict(dict)
        count = 0
        for line, verse in enumerate(verse_rows(REFERENCE), 1):
            tokens = [word for word, _ in verse]
            count += len(verse)
            for i, (word, marks) in enumerate(verse):
                if len(word) >= 2:
                    readings[context(tokens, i)][marks] = (line, i)
        self.assertEqual(count, 77800)
        conflicts = [list(group.values()) for group in readings.values() if len(group) > 1]
        self.assertEqual(conflicts, [], "numbered positions require a larger guard window")
