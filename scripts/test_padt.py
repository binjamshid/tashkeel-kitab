"""Only synthetic CoNLL-U inputs. No external text is required by CI."""
from collections import Counter
import unittest

from measure_padt import score, sentences

EXAMPLE = """# sent_id = synthetic
1\tلم\t_\tPART\t_\t_\t2\tadvmod\t_\t_
2\tيفتح\t_\tVERB\t_\tMood=Jus\t0\troot\t_\tVform=يَفْتَحْ
3\tالطفل\t_\tNOUN\t_\tCase=Nom\t2\tnsubj\t_\tVform=الطِّفْلُ
4-5\tبابه\t_\t_\t_\t_\t_\t_\t_\t_
4\tباب\t_\tNOUN\t_\tCase=Acc\t2\tobj\t_\t_
5\tه\t_\tPRON\t_\tCase=Gen\t4\tnmod\t_\t_
"""


class PadtTest(unittest.TestCase):
    def test_keep_fused_words_in_context_only(self):
        stats = Counter()
        rows = list(sentences(EXAMPLE, stats))
        self.assertEqual(rows[0][0], "لم يفتح الطفل بابه")
        self.assertEqual(stats["fused_parts"], 2)
        self.assertEqual(rows[0][1], [(3, 4, "mood", "مجزوم", "ْ"), (8, 5, "case", "مرفوع", "ُ")])

    def test_matched_surface_not_a_morphological_pass(self):
        rows = list(sentences(EXAMPLE, Counter()))
        response = [dict(offset=3, length=4, pos="اسم", state="مجزوم", ending="ْ", conflict=False, uncertain=False),
                    dict(offset=8, length=5, pos="اسم", state="مرفوع", ending="ُ", conflict=True, uncertain=False)]
        r = score(rows, [response])["counts"]
        self.assertEqual(r["mood"]["unresolved"], 1)
        self.assertEqual(r["mood"]["surface_correct"], 1)
        self.assertEqual(r["case"]["conflicting"], 1)
        self.assertEqual(r["case"]["correct"], 0)
        response[1].update(conflict=False, uncertain=True)
        r = score(rows, [response])["counts"]
        self.assertEqual(r["case"]["correct"], 1)
        self.assertEqual(r["case"]["unflagged"], 0)
        with self.assertRaisesRegex(ValueError, "shifted"):
            score(rows, [response[1:]])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            score(rows, [response + response])

    def test_invalid_structure(self):
        for data in [EXAMPLE.split("5\tه")[0], EXAMPLE.replace("4-5", "5-6"), EXAMPLE.replace("3\tالطفل", "2\tالطفل")]:
            with self.assertRaises(ValueError):
                list(sentences(data, Counter()))
