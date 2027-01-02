"""Local controls for the separate numbered grammar reference."""
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

import verse_grammar as grammar


class ReferenceControls(unittest.TestCase):
    def test_source_ids_are_independent_of_printed_word_numbers(self):
        rows = [
            dict(ID="1", Sura_No="2", Verse_No="21", Word_No="1", Without_Diacritics="يا"),
            dict(ID="2", Sura_No="2", Verse_No="21", Word_No="1", Without_Diacritics="أيها"),
        ]
        entries = list(grammar.grouped(rows))
        self.assertEqual([(i, k, plain) for i, k, plain, _ in entries], [(1, "2:21", "يا"), (2, "2:21", "أيها")])
        for bad in ([rows[1]], rows + [rows[0]], [rows[0], rows[1] | dict(ID="1")]):
            with self.assertRaises(ValueError):
                list(grammar.grouped(bad))

    def test_boundaries_require_exact_evidence(self):
        pair = [dict(Segmented_Word="بعد"), dict(Segmented_Word="ما")]
        item = (3305, "2:181", "بعدما", pair)
        self.assertEqual(list(grammar.align("2:181", ["بعد", "ما"], [item])),
                         [(3305, pair[:1]), (3305, pair[1:])])
        with self.assertRaises(ValueError):
            list(grammar.align("2:181", ["بعد", "ما"], [(*item[:3], pair[::-1])]))
        with self.assertRaises(ValueError):
            list(grammar.align("2:181", ["بعد", "ما"], [(201, *item[1:])]))
        with self.assertRaises(ValueError):
            list(grammar.align("2:181", ["بعد", "ما", "ما"], [item]))

    def test_do_not_transfer_a_case_when_letter_identity_differs(self):
        word = (36602, "17:32", "الزنا", [{}])
        later = (36603, "17:32", "إنه", [{}])
        self.assertEqual(list(grammar.align("17:32", ["الزنى", "إنه"], [word, later])),
                         [(0, []), (36603, [{}])])
        for changed in ("الزني", "الزناء", "الزَّنى"):
            with self.assertRaises(ValueError):
                list(grammar.align("17:32", [changed], [word]))
        with self.assertRaises(ValueError):
            list(grammar.align("17:33", ["الزنى"], [word]))

    def test_reject_unapproved_input_before_compilation(self):
        with TemporaryDirectory() as temp:
            source = Path(temp) / "unexpected.csv"
            source.write_text("ID,Sura_No,Verse_No\n1,1,1\n")
            with self.assertRaisesRegex(ValueError, "source checksum"):
                grammar.build(source)

    def test_shipped_index_reconciles_the_whole_edition(self):
        stored = grammar.PACK.read_bytes()
        stats = grammar.check(stored)
        self.assertEqual(stats["positions"], 77800)
        self.assertEqual(stats["assigned"], 77797)
        self.assertEqual(stats["verses"], 6236)
        self.assertEqual(stats["unmatched"], 3)
        for changed in (stored + b" ", stored[:500], b"{}"):
            with self.assertRaisesRegex(ValueError, "pack checksum"):
                grammar.check(changed)
