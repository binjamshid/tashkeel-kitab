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

    def test_shared_five_grams_block_calibration(self):
        with self.assertRaises(ValueError):
            fit(self.val, self.trace, self.val)

    def test_bad_trace_blocks_calibration(self):
        self.trace.write_text(self.trace.read_text().replace("كتبَ", "كتبا"))
        with self.assertRaises(ValueError):
            fit(self.val, self.trace, self.test)
