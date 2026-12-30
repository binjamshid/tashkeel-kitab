"""Negative controls for the diagnostic. These tests do not measure a model."""

import unittest
from endings import check, fixtures


class EndingChecks(unittest.TestCase):
    def setUp(self):
        self.rows = {r["id"]: r for r in fixtures()}

    def test_same_surface_different_roles(self):
        output = "جاء الطالبُ ثم رأيت الطالبَ"
        self.assertTrue(check(self.rows["repeated-first"], output))
        self.assertTrue(check(self.rows["repeated-second"], output))
        self.assertFalse(check(self.rows["repeated-second"], output[:-1] + "ِ"))

    def test_missing_and_conflicting_vowels(self):
        for output in ("جاء الطالب", "جاء الطالبِ", "جاء الطالبُِ", "جاء الطالبُُ"):
            self.assertFalse(check(self.rows["subject"], output))

    def test_suffix_cannot_hide_wrong_stem(self):
        self.assertTrue(check(self.rows["pronoun-object"], "قرأت كتابَهُ"))
        self.assertFalse(check(self.rows["pronoun-object"], "قرأت كتابِهُ"))

    def test_tanwin_before_alif(self):
        self.assertTrue(check(self.rows["kana-predicate"], "كان الطالب مجتهدًا"))
        self.assertFalse(check(self.rows["kana-predicate"], "كان الطالب مجتهدَاً"))

    def test_invalid_edits_fail_even_with_correct_final(self):
        for output in ("كَتَبَ الدرسُ", "كُتِبَ درسُ", "كُتِبَ  الدرسُ", "كُتِبَ الدرسُ!"):
            self.assertFalse(check(self.rows["passive"], output))

    def test_bad_coordinates_are_fixture_errors(self):
        for changes in ({"offset": "-8"}, {"letter": "ت"}, {"word": "0"}):
            with self.assertRaises(ValueError):
                check(self.rows["subject"] | changes, "جاء الطالبُ")


class GateChecks(unittest.TestCase):
    def test_gate_modes_and_mutations(self):
        import json
        from pathlib import Path
        import subprocess
        import sys
        import tempfile

        directory = Path(__file__).resolve().parent
        pinned = directory / "pinned.json"
        outputs = json.loads(pinned.read_text(encoding="utf-8"))["outputs"]
        with tempfile.TemporaryDirectory() as temp:
            candidate = Path(temp) / "outputs.json"

            def run(values, comparison=True):
                candidate.write_text(json.dumps(values), encoding="utf-8")
                command = [sys.executable, "-B", str(directory / "endings.py"), "--outputs", str(candidate)]
                if comparison:
                    command.extend(["--compare", str(pinned)])
                return subprocess.run(command, capture_output=True, text=True)

            self.assertEqual(run(outputs).returncode, 0)
            strict = run(outputs, comparison=False)
            self.assertEqual(strict.returncode, 1)
            self.assertEqual(len(json.loads(strict.stdout)["failed"]), 15)
            lost = run(outputs | {"على الطالب": "على الطالبُ"})
            self.assertEqual(lost.returncode, 1)
            self.assertIn("preposition", json.loads(lost.stdout)["failed"])
            damaged = run(outputs | {"جاء الطالب": "جاء طالبِ"})
            self.assertEqual(damaged.returncode, 1)
            self.assertIn("one nonempty output", run({}).stderr)

    def test_strict_success_with_synthetic_carriers(self):
        from endings import split, position

        outputs = {}
        for row in fixtures():
            text = row["input"]
            units = split(outputs.get(text, text))
            i = position(row, units)
            units[i] = row["letter"] + row["vowel"]
            outputs[text] = "".join(units)
        for row in fixtures():
            self.assertTrue(check(row, outputs[row["input"]]), row["id"])
