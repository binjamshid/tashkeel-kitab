"""Score one coherent reference per token and account for exclusions."""
from collections import Counter
import unittest

from measure_news import evaluate, segments


class NewsComparisons(unittest.TestCase):
    def test_variants_are_not_spliced(self):
        stats = Counter()
        items = list(segments("عَلِمَ/عُلِمَ كَتَبَ/كُتُبٌ", stats))
        self.assertEqual(stats["multiple_references"], 2)
        self.assertEqual(evaluate(items, ["عُلِمَ كُتُبٌ"])["wrong_words"], 0)
        score = evaluate(items, ["عَلِمَ كُتَبَ"])
        self.assertEqual(score["wrong_words"], 1)
        self.assertEqual(score["letter_errors"], 1)

    def test_different_letters_break_the_context(self):
        stats = Counter()
        items = list(segments("قرأ فِي/مِنْ 123 الكتاب", stats))
        self.assertEqual(len(items), 2)
        self.assertEqual(stats["unaligned_tokens"], 1)
        self.assertEqual(stats["boundary_tokens"], 1)
        with self.assertRaises(ValueError):
            evaluate(items, ["قرأ"])
        with self.assertRaises(ValueError):
            evaluate(items, ["قرأ", "الكتب"])

    def test_keyboard_replay_cannot_claim_a_different_context(self):
        from measure_keys import score
        cases = list(segments("عَلِمَ/عُلِمَ كَتَبَ/كُتُبٌ", Counter()))
        wrong = "0\tعَلِمَ كُتُبٌ"
        right = "accepted\tعَلِمَ كُتُبٌ"
        with self.assertRaisesRegex(ValueError, "context"):
            score(cases, [wrong], ignore_dagger=False, committed=True)
        with self.assertRaisesRegex(ValueError, "context"):
            score(cases, [right], ignore_dagger=False)
        with self.assertRaisesRegex(ValueError, "base letters"):
            score(cases, ["accepted\tعلم كتبوا"], ignore_dagger=False, committed=True)
        measured = score(cases, [right], ignore_dagger=False, committed=True)
        self.assertEqual(measured["words"], 2)
        self.assertEqual(measured["ending_errors"], 0)
        self.assertEqual(measured["word_errors"], 0)
