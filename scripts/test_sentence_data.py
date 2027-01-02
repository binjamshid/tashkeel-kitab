"""Small input controls. Real training assets are held outside CI."""
from pathlib import Path
import tempfile
import unittest

from scorer import parse, partition
from sentence_data import arrays, encode, inference_arrays, inference_windows, reserved_rows, windows


class SentenceInputs(unittest.TestCase):
    def test_start_end_multiple_marks(self):
        row = [parse(token)[:2] for token in ["وَ", "قَلَّ"]]
        data = encode(row)
        self.assertEqual([r[0] > 72 for r in data], [True, False, True])
        self.assertEqual([r[2] for r in data], [1, 2, 1])
        self.assertEqual([r[3] for r in data], [4, 4, 12])

    def test_does_not_cut_words(self):
        row = [parse(t)[:2] for t in ("عَلَى", "بَابِ", "الدَّارِ")]
        self.assertEqual(list(windows(row, 6)), [row[:2], row[2:]])
        with self.assertRaises(ValueError):
            list(windows(row, 2))

    def test_borrowed_neighbors_never_count_twice(self):
        sizes = [13, 14, 22, 23, 26, 10, 10, 8, 19, 9, 32, 32, 32, 31, 30, 17, 5]
        row = [("س"*width, bytes([i % 14])*width) for i, width in enumerate(sizes)]
        groups = list(inference_windows(row))
        self.assertGreater(len(groups), 2)
        self.assertGreater(sum(len(chunk) for chunk, _ in groups), len(row))
        owned = []
        for chunk, mask in groups:
            self.assertEqual(len(mask), sum(len(w) for w, _ in chunk))
            self.assertLessEqual(len(mask), 128)
            offset = 0
            for word in chunk:
                flags = mask[offset:offset+len(word[0])]
                self.assertEqual(len(set(flags)), 1)
                if flags[0]:
                    owned.append(word)
                offset += len(word[0])
        self.assertEqual(owned, row)
        with self.assertRaisesRegex(ValueError, "overlap"):
            list(inference_windows(row, overlap=128))

    def test_overlap_matches_the_original_budget_and_excludes_padding(self):
        with tempfile.TemporaryDirectory() as directory:
            file = Path(directory)/"words"
            file.write_text(" ".join(["سَلَامٌ", "عَلَيْكُمْ"] * 70), encoding="utf-8")
            plain, _ = arrays(file, train=False)
            data, keep = inference_arrays(file)
            self.assertTrue((plain[plain[..., 0] != 0] == data[keep]).all())
            self.assertFalse(keep[data[..., 0] == 0].any())
            self.assertEqual(((data[..., 0] > 72) & keep).sum(), 140)

    def test_refuse_missing_or_broken_labels(self):
        for label in (b"", bytes([15])):
            with self.assertRaises(ValueError):
                encode([("ق", label)])
        with tempfile.TemporaryDirectory() as root:
            p = Path(root) / "empty"
            p.write_text("قلم")
            with self.assertRaises(ValueError):
                arrays(p, train=False)


    def test_secondary_validation_only_uses_reservations(self):
        with tempfile.TemporaryDirectory() as root:
            directory = Path(root)
            prefix, data, out = [directory / s for s in ["one", "both", "held"]]
            prefix.write_text("قَرَأَ الطَّالِبُ\n")
            data.write_text("زَائِرٌ\n")
            with self.assertRaisesRegex(ValueError, "prefix"):
                reserved_rows(data, prefix, out, 1)
            examples = ["عَلَمٌ " + "ش" * k for k in range(1, 200)]
            data.write_text(prefix.read_text() + "\n".join(examples))
            self.assertEqual(reserved_rows(data, prefix, out, 6), 6)
            rows = out.read_text().splitlines()
            self.assertEqual(len(rows), 3)
            for row in rows:
                self.assertEqual(partition("علم " + row.split()[1]), "reserved")

    def test_layout_and_invalid_weights(self):
        from check_sentence import BYTE_COUNT, decode, forward
        raw = bytearray(BYTE_COUNT)
        raw[:8] = b"TKBIDI01"
        raw[-21] = 0x40
        model = decode(raw)
        self.assertEqual(forward(model, "سَأَلَ عِلْم"), bytes([4, 4, 4, 6, 7, 4]))
        with self.assertRaisesRegex(ValueError, "artifact"):
            decode(raw[:-1])
        raw[9] = 0x7c
        with self.assertRaisesRegex(ValueError, "weights"):
            decode(raw)

    def test_keyboard_uses_complete_left_words_and_no_future(self):
        from sentence_data import keyboard_index, keyboard_windows
        import numpy as np
        seq = encode([parse(t)[:2] for t in ["مَا", "قَدْ", "قَالَ", "لَهُ", "صَاحِبُهُ"]])
        x = np.zeros((2, 128, 4), dtype=np.uint8)
        x[:, :len(seq)] = seq
        ids = keyboard_index(x)
        self.assertEqual(ids[3].tolist(), [0, 2, 7, 9])
        self.assertEqual(ids[5].tolist(), [1, 0, 0, 2])
        rows, active = keyboard_windows(x, ids[3:4], 16)
        np.testing.assert_equal(rows[0, :7], x[0, 2:9])
        self.assertEqual(active.sum(), 2)
        self.assertFalse(rows[0, 7:].any())
        changed = x.copy()
        changed[0, 9:] = 255
        np.testing.assert_equal(rows, keyboard_windows(changed, ids[3:4], 16)[0])
        with self.assertRaisesRegex(ValueError, "truncated"):
            keyboard_windows(x, ids[3:4], 6)

    def test_large_keyboard_keeps_only_the_pending_word_regardless_of_width(self):
        from check_sentence import BYTE_COUNT, decode, forward
        raw = bytearray(BYTE_COUNT)
        raw[:8] = b"TKKEYS03"
        raw[-21] = 0x40
        keys = decode(raw)
        for phrase in ("رأى من قبل عِلْم", "في عِلْم", "عِلْم"):
            self.assertEqual(forward(keys, phrase), bytes([6, 7, 4]))
        raw[:8] = b"TKBIDI01"
        self.assertEqual(len(forward(decode(raw), "في عِلْم")), 5)
        raw[:8] = b"TKKEYS02"
        with self.assertRaisesRegex(ValueError, "artifact"):
            decode(raw)

    def test_second_keyboard_format_never_becomes_an_editor(self):
        from check_sentence import decode, forward
        raw = bytearray(1_671_206)
        raw[:8] = b"TKKEYS02"
        raw[-21] = 0x40
        model = decode(raw)
        self.assertEqual(forward(model, "رأى من قبل عِلْم"), bytes([6, 7, 4]))
        raw[:8] = b"TKKEYS01"
        with self.assertRaisesRegex(ValueError, "artifact"):
            decode(raw)
        raw[:8] = b"TKKEYS02"
        raw[9] = 0x7c
        with self.assertRaisesRegex(ValueError, "weights"):
            decode(raw)
