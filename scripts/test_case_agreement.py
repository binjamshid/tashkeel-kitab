"""Synthetic interface checks. The benchmark stays outside the checkout."""
import unittest
from case_agreement import observed_sign, inspect_target, validate, summarize


class CaseAgreementTests(unittest.TestCase):
    def setUp(self):
        self.target = dict(i=0, word="كتابه", suffix_len=1, roles=["مفعول به"], case="mansub",
                           sign="fatha", sign_type="haraka", gold_mark="fatha", gold_tanwin=False,
                           before_wasl=False)
        self.item = dict(id="example", text="كتابه", targets=[self.target])
        self.word = dict(offset=0, marks=["ِ", "َ", "", "َ", "ُ"], role="مفعول به", state="منصوب",
                         sign="الفتحة الظاهرة", carrier=3, conflict=False, review=False, protected=False)

    def test_role_state_sign_vowel_and_suffix_come_from_the_same_occurrence(self):
        actual = inspect_target(self.target, self.word)
        self.assertTrue(actual["consistent"])
        self.assertTrue(actual["role"])
        for replacement in (dict(role="فاعل"), dict(sign="الضمة الظاهرة"), dict(state="مرفوع"),
                            dict(marks=["ِ", "َ", "", "ِ", "ُ"]), dict(carrier=4), dict(conflict=True)):
            self.assertFalse(inspect_target(self.target, self.word | replacement)["consistent"])
        change = inspect_target(self.target, self.word | dict(state="مرفوع"))
        self.assertTrue(change["mark"])
        self.assertFalse(change["case_and_sign"])

    def test_source_lookup_is_not_automatic_analysis(self):
        ref = dict(mode="ACCUSATIVE", sign="FATHA", role="OBJ", needsReview=False)
        disagreement = self.word | dict(state="مرفوع", reference=ref)
        with self.assertRaisesRegex(ValueError, "unprotected"):
            inspect_target(self.target, disagreement)
        actual = inspect_target(self.target, disagreement | dict(protected=True))
        self.assertTrue(actual["reference_case_and_sign"])
        self.assertFalse(actual["case_and_sign"])
        self.assertFalse(actual["consistent"])

    def test_support_alif_liaison_and_nunation_do_not_change_the_grammatical_sign(self):
        expected = self.target | dict(word="بابا", suffix_len=0, gold_tanwin=True)
        for marks in [["َ", "", "ً", ""], ["َ", "", "", "ً"]]:
            self.assertTrue(inspect_target(expected, self.word | dict(marks=marks, carrier=2))["consistent"])
        item = self.target | dict(word="يكتب", roles=["فعل مضارع"], case="majzum", sign="sukun",
                                  suffix_len=0, before_wasl=True, gold_mark="kasra")
        reading = dict(self.word, marks=["َ", "ْ", "ُ", "ْ"], role="فعل مضارع", state="مجزوم", sign="السكون")
        self.assertTrue(inspect_target(item, reading)["mark"])
        self.assertFalse(inspect_target(item | dict(before_wasl=False), reading)["mark"])
        self.assertEqual(observed_sign("الفتحة المقدرة"), "muqaddara")

    def test_missing_and_repeated_spans_do_not_get_credit(self):
        validate(self.item, [self.word])
        for wrong in ([], [self.word, self.word], [self.word | dict(offset=1)],
                      [self.word | dict(marks=["", "", ""])], [self.word | dict(marks=["", "", "", "َُ", ""])]):
            with self.assertRaises(ValueError):
                validate(self.item, wrong)
        for wrong in (dict(i=1), dict(i=-1), dict(word="كتاب"), dict(suffix_len=5)):
            with self.assertRaises(ValueError):
                validate(self.item | dict(targets=[self.target | wrong]), [self.word])

    def test_skip_counts_and_nonsurface_signs_remain_explicit(self):
        item = self.item | dict(text="كتابه بابان باب",
                               targets=[self.target, self.target | dict(i=1, word="بابان", sign_type="letter",
                                        suffix_len=0, sign="alif"), dict(i=2, word="باب", skip=True)])
        second = self.word | dict(offset=6, sign="الألف", marks=["َ", "", "َ", "", "ِ"], review=True)
        third = self.word | dict(offset=12, marks=["", "", ""])
        report = summarize([item], [[self.word, second, third]])
        self.assertEqual((report["eligible"], report["excluded"], report["marked"]), (2, 1, 1))
        self.assertEqual(report["hits"]["case_and_sign"], 2)
        self.assertEqual(report["hits"]["mark"], 1)
        self.assertEqual(report["hits"]["review"], 1)
        with self.assertRaises(ValueError):
            summarize([item], [])
