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

    def test_macro_state_exposes_abstentions(self):
        rows = list(sentences(EXAMPLE, Counter()))
        response = [dict(offset=3, length=4, pos="فعل مضارع", state="مرفوع", ending="ُ", conflict=False, uncertain=True),
                    dict(offset=8, length=5, pos="اسم", state="مرفوع", ending="ُ", conflict=False, uncertain=False)]
        result = score(rows, [response])
        self.assertEqual(result["metrics"]["mood"]["macro_f1"], 0)
        self.assertEqual(result["metrics"]["case"]["macro_f1"], 1)
        self.assertEqual(result["metrics"]["case"]["per_class"]["مرفوع"]["support"], 1)
        response[1]["conflict"] = True
        self.assertEqual(score(rows, [response])["metrics"]["case"]["macro_f1"], 0)

    def test_role_state_and_head_are_independent(self):
        from syntax_metrics import relation_report
        text = EXAMPLE.replace("Mood=Jus", "Mood=Jus|Voice=Act")
        rows = list(sentences(text, Counter()))
        item = dict(offset=8, length=5, pos="اسم", state="مرفوع", role="فاعل", governor=3,
                    conflict=False, uncertain=True)
        result = relation_report(text, rows, [[item]])
        self.assertEqual(result["counts"]["total"], 1)
        self.assertEqual(result["counts"]["joint_correct"], 1)
        self.assertEqual(result["counts"]["unflagged"], 0)
        item["governor"] = 0
        mismatch = relation_report(text, rows, [[item]])
        self.assertEqual(mismatch["counts"]["role_correct"], 1)
        self.assertEqual(mismatch["counts"]["joint_correct"], 0)
        item.update(governor=3, role="مفعول به", uncertain=False)
        wrong = relation_report(text, rows, [[item]])
        self.assertEqual(wrong["counts"]["role_correct"], 0)
        self.assertEqual(wrong["counts"]["joint_correct"], 0)
        self.assertEqual(wrong["counts"]["unflagged"], 1)
        with self.assertRaisesRegex(ValueError, "Missing"):
            relation_report(text, rows, [[]])
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            relation_report(text, rows, [[item, item]])
        with self.assertRaisesRegex(ValueError, "Missing"):
            relation_report(text, rows, [[dict(item, length=3)]])

    def test_preposition_is_not_the_dependency_parent(self):
        from syntax_metrics import relation_report
        text = """1\tجلس\t_\tVERB\t_\tVoice=Act\t0\troot\t_\t_
2\tفي\t_\tADP\t_\t_\t3\tcase\t_\t_
3\tبيت\t_\tNOUN\t_\tCase=Gen|Definite=Cons\t1\tobl\t_\t_
4\tالطبيب\t_\tNOUN\t_\tCase=Gen\t3\tnmod\t_\t_
5\tالجديد\t_\tADJ\t_\tCase=Gen\t4\tamod\t_\t_
"""
        rows = list(sentences(text, Counter()))
        outputs = [dict(offset=offset, length=size, pos=pos, role=role, state="مجرور",
                        governor=head, conflict=False, uncertain=False)
                   for offset, size, pos, role, head in [(7, 3, "اسم", "اسم مجرور", 4),
                                                         (11, 6, "اسم", "مضاف إليه", 7),
                                                         (18, 6, "صفة", "نعت", 11)]]
        result = relation_report(text, rows, [outputs])
        self.assertEqual(result["counts"]["joint_correct"], 3)
        self.assertEqual(result["metrics"]["macro_f1"], 1)
        outputs[0]["governor"] = 0
        outputs[1]["conflict"] = True
        outputs[2]["state"] = "منصوب"
        changed = relation_report(text, rows, [outputs])
        self.assertEqual(changed["counts"]["total"], 3)
        self.assertEqual(changed["counts"]["joint_correct"], 0)
        self.assertEqual(changed["counts"]["role_correct"], 2)
        self.assertAlmostEqual(changed["metrics"]["macro_f1"], 2/3)
