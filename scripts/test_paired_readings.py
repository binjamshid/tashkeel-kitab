"""Small controls on scoring, pairing, strict output and context."""
from collections import Counter
import json
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from paired_readings import decode_output, evaluate, input_rows, main, probe_output, token_counts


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

    def test_sukun_comparison_has_identical_inputs_models_and_unmodified_readings(self):
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "two-inputs"
            source.write_text("مِنْ\nعَنْ\n", encoding="utf-8")
            args = ["paired_readings", str(source), "--mode", "editor", "--font", str(source),
                    "--probe", str(source), "--sentence", str(source), "--syntax", str(source), "--compare-sukun"]
            with patch.object(sys, "argv", args), \
                    patch("paired_readings.probe_output", side_effect=[["مِنَ","عَنْ"],["مِنْ","عَنْ"]]) as run, \
                    patch("builtins.print") as report:
                main()
            original, alternative = [call.args[0] for call in run.call_args_list]
            self.assertEqual(alternative, [*original, "--underlying-sukun"])
            self.assertEqual(run.call_args_list[0].args[1], run.call_args_list[1].args[1])
            result = json.loads(report.call_args.args[0])
            self.assertEqual(result["conventions"], {"baseline":"connected", "candidate":"underlying_sukun"})
            self.assertEqual(result["baseline"]["numerator"]["last"], 1)
            self.assertEqual(result["candidate"]["numerator"]["last"], 2)
            self.assertEqual(result["sha256"]["reference"], result["sha256"]["font"])
            with patch.object(sys, "argv", args + ["--prior-sentence", str(source)]):
                with self.assertRaisesRegex(ValueError, "single editor"):
                    main()

    def test_comparing_editor_fits_requires_two_distinct_models_and_the_same_context(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            old, new, text = (root/p for p in ("old.bin", "new.bin", "text"))
            old.write_bytes(b"one")
            new.write_bytes(b"one")
            text.write_text("قَالَ\nكَتَبَ\n", encoding="utf-8")
            options = ["paired_readings",str(text),"--mode","editor","--font",str(text),
                       "--probe",str(text),"--sentence",str(new),"--prior-sentence",str(old)]
            with patch.object(sys, "argv", options):
                with self.assertRaisesRegex(ValueError, "identical"):
                    main()
            new.write_bytes(b"two")
            with patch.object(sys, "argv", options + ["--syntax", str(text)]), \
                    patch("paired_readings.probe_output", return_value=["قَالَ", "كَتَبَ"]) as run, \
                    patch("builtins.print"):
                main()
                previous, current = [call.args[0] for call in run.call_args_list]
                self.assertEqual(previous[3], old)
                self.assertEqual(current[3], new)
                self.assertEqual(previous[:3], current[:3])
                self.assertEqual(previous[5:], current[5:])
                self.assertEqual(previous[5], "--syntax")
