"""Generated examples for the candidate selector. No linguistic score is implied."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from calibrate_editor import fit, replay


class CalibrationTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.val = self.root / "val"
        self.test = self.root / "test"
        self.trace = self.root / "trace"
        self.val.write_text("كتبَ ولدٌ درسًا في دارٍ يومَ أمسِ\n" * 40)
        self.test.write_text("قال الرجل كلاما في السوق صباحا\n")
        self.trace.write_text("".join(
            f"7\t{i}\t{role}\tاسم\t0\t0\t2\t{p}\t{p}\t{g}\n"
            for i, (role, p, g) in enumerate([
                ("غير محسوم", "كتبَ", "كتبَ"), ("فاعل", "ولدِ", "ولدٌ"), ("مفعول", "درسًا", "درسًا"),
                ("حرف", "في", "في"), ("مجرور", "دارٍ", "دارُ"), ("ظرف", "يومَ", "يومَ"),
                ("مضاف", "أمسِ", "أمسِ")
            ])) * 40)

    def test_only_supported_disagreements_change(self):
        policy = fit(self.val, self.trace, self.test)
        totals = replay(self.val, self.trace, policy)
        self.assertEqual(totals["pinned"]["wrong_words"], 40)
        self.assertEqual(totals["grammar"]["wrong_words"], 40)
        self.assertEqual(totals["selected"]["wrong_words"], 0)

        # Replay unmarked synthetic fragments independently, without fitting on them.
        cases = [
            # An ungoverned fragment must not inherit the font's default kasra.
            ("العملُ", [("مبتدأ", 1, 0, 4, "العملِ", "العملِ", "العملُ")]),
            # An uncertain modifier must not displace its certain head's reading.
            ("كتابُ الطالبِ الجديدُ", [
                ("مبتدأ", 0, 0, 3, "كتابٍ", "كتابٍ", "كتابُ"),
                ("مضاف إليه", 0, 1, 5, "الطالبَ", "الطالبَ", "الطالبِ"),
                ("نعت", 1, 1, 5, "الجديدُ", "الجديدُ", "الجديدِ"),
            ]),
            # A nearby unknown token does not cancel a supported genitive.
            ("بينَ الجدارِ غامض", [
                ("ظرف", 0, 0, 2, "بينَ", "بينَ", "بينَ"),
                ("مضاف إليه", 0, 1, 5, "الجدارِ", "الجدارَ", "الجدارِ"),
                ("غير محسوم", 1, 0, -1, "غامض", "غامض", "غامض"),
            ]),
            # Abstention and agreement on the ending must preserve the grammar's full reading.
            ("قَلَمٌ", [("مبتدأ", 1, 0, 2, "قلم", "قلم", "قَلَمٌ")]),
            ("وَلَدٌ", [("مبتدأ", 1, 0, 2, "ولدٌ", "ولدٌ", "وَلَدٌ")]),
            # The final nun is not the grammatical carrier of a dual.
            ("رأيتُ الطالبَيْنِ", [
                ("فعل ماض", 0, 0, -1, "رأيتُ", "رأيتُ", "رأيتُ"),
                ("مفعول به", 1, 1, 6, "الطالبِينَ", "الطالبِينَ", "الطالبَيْنِ"),
            ]),
        ]
        for gold, rows in cases:
            with self.subTest(gold=gold):
                self.val.write_text(gold + "\n")
                self.trace.write_text("".join(
                    f"{len(rows)}\t{i}\t{role}\tاسم\t{uncertain}\t{governed}\t{carrier}\t{p}\t{m}\t{g}\n"
                    for i, (role, uncertain, governed, carrier, p, m, g) in enumerate(rows)))
                result = replay(self.val, self.trace, {"rules": {}, "exceptions": []})
                self.assertEqual(result["selected"]["wrong_words"], 0)

    def test_shared_five_grams_block_calibration(self):
        with self.assertRaises(ValueError):
            fit(self.val, self.trace, self.val)

    def test_bad_trace_blocks_calibration(self):
        self.trace.write_text(self.trace.read_text().replace("كتبَ", "كتبا"))
        with self.assertRaises(ValueError):
            fit(self.val, self.trace, self.test)
