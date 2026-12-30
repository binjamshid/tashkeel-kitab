"""Small controls on scoring, pairing, strict output and context."""
from collections import Counter
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from paired_readings import decode_output, evaluate, input_rows, probe_output, token_counts


class PairTests(unittest.TestCase):
    def test_complete_variant_only_and_separate_null_and_required_counts(self):
        got = token_counts("كتب", [("َ","َ","َ"), ("ُ","ِ","َ")], ("َ","ِ","َ"))
        self.assertEqual(got["wer"], (True, 1))
        self.assertEqual(got["der"], (1, 3))
        self.assertEqual(got["required"], (True, True))
        optional = token_counts("ل", [("",),("ِ",)], ("",))
        self.assertEqual(optional["null_fp"], (False, False))
        self.assertEqual(optional["required"], (False, False))

    def test_support_alif_and_missing_marks(self):
        got = token_counts("يدا", [("َ","ً","")], ("َ","",""))
        self.assertEqual(got["last"], (True,1))
        self.assertEqual(got["support_alif"], (False,True))
        self.assertEqual(token_counts("من", [("ِ","ْ")], ("ِ",""))["required"], (False,True))

    def test_invalid_or_shifted_output_is_rejected(self):
        row = [("علم", [("ِ","ْ","ٌ")])]
        for variant in ("علم.", " علْم", "عَلَّمَ!", "قلم", "عَلْمٌٌ", "عَلِّمّْ", "علم علم"):
            with self.subTest(variant=variant), self.assertRaises(ValueError):
                list(decode_output(row, variant, False))

    def test_diagnostic_pairs_stay_on_the_original_lines(self):
        rows = list(input_rows("مِنْ | فِي\nعِلْمٌ\n", False, Counter()))
        old = ["مِنِ", "فِي", "عِلْمٌ"]
        new = ["مِنْ", "فِي", "عِلْمِ"]
        self.assertEqual([g for g, _ in rows], [0,0,1])
        report = evaluate(rows, old, new, ignore_dagger=True)
        self.assertEqual(report["lines"], 2)
        self.assertEqual(report["ending_changes"], {"recovered": 1, "lost": 1, "both_correct": 1})
        self.assertEqual(report["candidate"]["rates"]["last"], 2/3)
        self.assertEqual(report["candidate"]["numerator"]["excess_kasra"], 1)
        self.assertNotIn("عِلْمٌ", json.dumps(report, ensure_ascii=False))
        self.assertFalse("ece" in report["candidate"]["rates"])
        with self.assertRaises(ValueError):
            evaluate(rows, old[:-1], new, ignore_dagger=True)
        with self.assertRaisesRegex(ValueError, "insufficient"):
            evaluate(rows[:2], old[:2], new[:2], ignore_dagger=True)

    def test_context_flags_checked_before_scoring(self):
        for mode, flag in (("committed","0"),("direct","accepted"),("editor","2")):
            with patch("paired_readings.subprocess.run", return_value=SimpleNamespace(stdout=flag+"\tقَالَ\n")):
                with self.assertRaises(ValueError):
                    list(probe_output(["probe"], ["قال"], mode))
