import base64
import re
import tempfile
import zlib
import unittest
from pathlib import Path

import scorer


class ScorerTests(unittest.TestCase):
    def test_budget_keeps_most_supported_rows_deterministically(self):
        model = {i: (i * 10, [(255, bytes([i]))]) for i in (1, 2, 3)}
        budget = len(scorer.encode({1: model[1]}))
        for data in (model, dict(reversed(model.items()))):
            small = scorer.compact(data, budget)
            self.assertEqual(list(small), [3])
            self.assertEqual(len(scorer.encode(small)), budget)
        with self.assertRaises(ValueError):
            scorer.compact(model, 0)
        with self.assertRaises(ValueError):
            scorer.compact(model, scorer.MAX_BYTES + 1)

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.path = Path(self.directory.name) / "train.txt"

    def test_split_deduplication_and_boundaries(self):
        self.path.write_text("كَتَبَ قَلَمًا، مَرَّ\nكُتِبَ قَلَمًا، مَرَّ\n", encoding="utf8")
        stats = scorer.Counter()
        rows = list(scorer.segments(self.path, stats))
        self.assertEqual([[w for w, _ in row] for row in rows], [["كتب", "قلما"], ["مر"]])
        self.assertEqual(stats["duplicate_lines"], 1)
        self.assertEqual(scorer.partition("كتب قلما"), "fit")
        self.path.write_text("خَ\nخُ\n", encoding="utf8")
        self.assertEqual(list(scorer.segments(self.path, stats, fit=True)), [])
        self.assertEqual(stats["reserved_lines"], 1)

    def test_empty_or_unmarked_training_fails(self):
        self.path.write_text("abc\nقال\n", encoding="utf8")
        with self.assertRaises(ValueError):
            scorer.train(self.path)

    def test_artifact_and_context(self):
        # Extra words distinguish training lines while keeping the target pair fixed.
        self.path.write_text("".join(
            f"{x} كَتَبَ الدَّرْسَ\n{x} كُتِبَ الدَّرْسُ بَعْدَ\n"
            for x in "ابتثجحخدذرزسشصضطظعغفقكلمنهوي"
        ), encoding="utf8")
        model, _ = scorer.train(self.path)
        data = scorer.encode(model)
        self.assertEqual(data, scorer.encode(scorer.train(self.path)[0]))
        swift = Path(__file__).resolve().parents[1] / "ios/Tests/ArabicScorerTests.swift"
        fixture = re.search(r"VEtTQ09S[A-Za-z0-9+/=]+", swift.read_text()).group()
        self.assertEqual(base64.b64decode(fixture, validate=True), data)
        decoded = scorer.decode(data)
        self.assertEqual(scorer.predict(decoded, ["الدرسج"], ["الدرسجِ"], True), ["الدَّرسجِ"])
        self.assertEqual(scorer.predict(decoded, ["كُتب", "الدرس"], ["كتب", "الدرس"], True),
                         ["كُتِبَ", "الدَّرْسُ"])
        self.assertEqual(scorer.predict(decoded, ["كُتِبَ", "الدرس"], ["كَتَبَ", "الدرس"], True),
                         ["كُتِبَ", "الدَّرْسُ"])
        self.assertEqual(scorer.predict(decoded, ["كَتَبَ", "الدرس"], ["كُتِبَ", "الدرس"], True),
                         ["كَتَبَ", "الدَّرْسَ"])
        self.assertEqual(scorer.predict(decoded, ["كتب", "الدرس", "بعد"], ["كتب", "الدرس", "بعد"], False)[1],
                         "الدَّرْسُ")
        self.assertEqual(scorer.predict(decoded, ["كتب", "الدرس", "بعد"], ["كتب", "الدرس", "بعد"], True)[1],
                         scorer.predict(decoded, ["كتب", "الدرس"], ["كتب", "الدرس"], True)[1])
        self.assertFalse(scorer.predict(decoded, ["كتب", "الدرس"], ["كتب", "الدرس"], True)[1].endswith("ُ"))
        for bad in (data[:-1], data + b"x", data[:20] + bytes([data[20] ^ 1]) + data[21:]):
            with self.assertRaises(ValueError):
                scorer.decode(bad)

    def test_character_transition_uses_previous_output_and_abstains_at_end(self):
        model = {
            scorer.key(scorer.transition("كتب", 0, 0)): (60, [(255, bytes([5]))]),
            scorer.key(scorer.transition("كتب", 1, 5)): (60, [(255, bytes([6]))]),
            scorer.key(scorer.transition("كتب", 2, 6)): (60, [(255, bytes([4]))]),
        }
        self.assertEqual(scorer.predict(model, ["كتب"], ["كَتَبْ"], True), ["كُتِبْ"])
        self.assertEqual(scorer.predict(model, ["كَتب"], ["كَتَبْ"], True), ["كَتَبْ"])

    def test_checks_structural_errors_after_valid_checksum(self):
        data = scorer.encode({1: (8, [(255, b"\x04")])})
        for index, value in ((24, 99), (30, 0), (31, 9), (32, 0), (33, 15)):
            broken = bytearray(data)
            broken[index] = value
            broken[12:16] = zlib.crc32(broken[16:]).to_bytes(4, "little")
            with self.assertRaises(ValueError):
                scorer.decode(broken)

    def test_low_support_and_unknown_tail_retain_baseline(self):
        for support, mass in ((7, 255), (80, 220)):
            model = {scorer.key(b"W" + "ب".encode()): (support, [(mass, bytes([4]))])}
            self.assertEqual(scorer.predict(model, ["ب"], ["بِ"], False), ["بِ"])

    def test_diagnostic_ablations_and_keyboard_prefixes(self):
        row = [("كتب", bytes([4, 4, 4])), ("بعد", bytes([4, 7, 4]))]
        calls = []
        def shape(words):
            calls.append(words)
            return words
        model = {scorer.key(b"W" + "كتب".encode()): (8, [(255, row[0][1])])}
        result = scorer.benchmark([row], model, model, shape)
        self.assertEqual(calls, [["كتب", "بعد"], ["كتب"], ["كتب", "بعد"]])
        self.assertEqual(len(result), 12)
        for path in ("editor/", "keyboard/"):
            self.assertEqual(result[path+"unscored"]["letter_errors"], 6)
            self.assertEqual(result[path+"quantized"]["fixed_letters"], 3)
            self.assertEqual(result[path+"characters"]["fixed_letters"], 0)
            self.assertEqual(result[path+"quantized"]["required_ending_errors"], 1)
        with self.assertRaises(ValueError):
            scorer.benchmark([], {}, {}, shape)

    def test_explicit_and_unsupported(self):
        words = ["مَرَّ", "سُ", "دّ", "بَّ", "مَُ", "تـ", "x", "ب"]
        base = ["مَرَّ", "سَ", "دَ", "بَّ", "مَ", "ت", "y", "تَ"]
        self.assertEqual(scorer.predict({}, words, base, True),
                         ["مَرَّ", "سُ", "دَّ", "بَّ", "مَُ", "تـ", "x", "ب"])
        self.assertEqual(scorer.predict({}, ["بَ", "ت"], [], True), ["بَ", "ت"])
        self.assertEqual(scorer.predict({}, ["ب"], ["بَٰ"], False), ["بَٰ"])


if __name__ == "__main__":
    unittest.main()
