"""Synthetic scorer controls. No model outputs or attested passages."""

import unittest

from quality_score import evaluate


def reading(form="كِتابُهُ", **fields):
    return dict(form=form, carrier=3, role="subject", state="nom", sign="damma",
                status="visible", governor="implicit", cause="nominative",
                head="root", rationale="rule1", segmentation=[4]) | fields


def example(**fields):
    return dict(id="o", sentence="s", span=[0, 5], construction="noun", oov=False,
                mandatory=True, unresolved=False, suffix=4, readings=[reading()], witness=None) | fields


def prediction(*readings, **fields):
    return dict(id="o", confidence=.99, readings=list(readings or [reading()]),
                abstain=None, witness=None) | fields


class Controls(unittest.TestCase):
    def assess(self, pred, gold=None, source="كتابه"):
        return evaluate(gold or example(), pred, source, "editor")

    def test_wrong_carrier_same_last(self):
        scores = self.assess(prediction(reading("كِتابِهُ")))
        self.assertEqual(scores["last"], (1, 1))
        self.assertEqual(scores["carrier"], (0, 1))
        self.assertEqual(scores["excess_kasra"], (1, 1))
        self.assertEqual(scores["required"], (0, 1))
        self.assertEqual(scores["suffix"], (1, 1))

    def test_shifted_role_cannot_hide_behind_vowels(self):
        scores = self.assess(prediction(reading(role="object", governor="verb")))
        self.assertEqual(scores["whole"], (0, 1))
        self.assertEqual(scores["governor"], (0, 1))
        self.assertEqual(scores["mandatory_error"], (1, 1))

    def test_wrong_attachment_correct_spelling(self):
        for change in (dict(carrier=4), dict(sign="alif"), dict(status="estimated"),
                       dict(cause="other"), dict(head="other"), dict(segmentation=[])):
            with self.subTest(change=change):
                scores = self.assess(prediction(reading(**change)))
                self.assertEqual(scores["whole"], (0, 1))
                self.assertEqual(scores["last"], (1, 1))

    def test_missing_mark_and_support_alif(self):
        self.assertEqual(self.assess(prediction(reading("كِتابهُ")))["required"], (0, 1))
        gold = example(readings=[reading("كتابًا", segmentation=[])], suffix=None)
        scores = self.assess(prediction(reading("كتاباً", segmentation=[])), gold, "كتابا")
        self.assertEqual(scores["carrier"], (0, 1))
        self.assertEqual(scores["last"], (0, 1))

    def test_full_and_internal_der(self):
        scores = self.assess(prediction(reading("كِتابِهُ")))
        self.assertEqual(scores["der"], (1, 5))
        self.assertEqual(scores["der_internal"], (0, 4))
        self.assertEqual(scores["wer_internal"], (0, 1))
        self.assertEqual(scores["wer_marked"], (1, 1))

    def test_locked_marks_and_canonical_equivalence(self):
        gold = example(readings=[reading("كِتابُّهُ")])
        self.assertEqual(self.assess(prediction(reading("كِتابُّهُ")), gold)["whole"], (1, 1))
        for form in ("كِتابُّهُ", "كِتابُهُ", "كِتابُُهُ", "كِتابُِهُ", "قِتابُّهُ"):
            with self.subTest(form=form), self.assertRaises(ValueError):
                self.assess(prediction(reading(form)), gold, "كتابُّه")

    def test_ambiguous_must_match_one_coherent_reading(self):
        second = reading("كِتابَهُ", role="object", state="acc", sign="fatha")
        gold = example(readings=[reading(), second], unresolved=True)
        mixed = reading("كِتابَهُ")
        bad = self.assess(prediction(mixed), gold)
        self.assertEqual(bad["ambiguous_top3"], (0, 1))
        self.assertEqual(bad["unsafe_certainty"], (1, 1))
        self.assertNotIn("carrier", bad)
        good = self.assess(prediction(mixed, second, confidence=.4, abstain="ambiguous"), gold)
        self.assertEqual(good["ambiguous_top3"], (1, 1))
        self.assertEqual(good["unsafe_certainty"], (0, 1))

    def test_abstention_never_earns_required_mark(self):
        scores = self.assess(prediction(confidence=.3, abstain="uncertain"))
        self.assertEqual(scores["required"], (0, 1))
        self.assertEqual(scores["whole"], (0, 1))
        self.assertEqual(scores["high_precision"], (0, 0))

    def test_forged_or_shifted_reference(self):
        ref = {"class": "verified", "source": "synthetic", "edition": "ed", "locator": "L",
               "span": [0, 5], "locus": [2, 4], "argument": "A", "variants": ["v1"]}
        gold = example(witness=ref)
        self.assertEqual(self.assess(prediction(witness=ref), gold)["reference"], (1, 1))
        for k, v in (("edition", "other"), ("locator", "elsewhere"), ("locus", [1, 3]),
                     ("argument", "B"), ("variants", ["v2"]), ("span", [0, 4])):
            with self.subTest(k=k):
                scores = self.assess(prediction(witness=ref | {k: v}), gold)
                self.assertEqual(scores["false_attribution"], (1, 1))
        self.assertEqual(self.assess(prediction(witness=ref))["false_attribution"], (1, 1))
        with self.assertRaises(ValueError):
            self.assess(prediction(witness=ref | {"locus": [2, 8]}), gold)

    def test_lexical_partial_refusal_and_invalid_metrics(self):
        for value in (-1, 2, float("nan"), True):
            with self.assertRaises(ValueError):
                self.assess(prediction(confidence=value))
        with self.assertRaises(ValueError):
            self.assess(prediction(reading(), reading()))
        with self.assertRaises(ValueError):
            self.assess(prediction(reading(carrier=-1)))
        scores = self.assess(prediction(witness={"class": "outside"}), example(witness={"class": "outside"}))
        self.assertEqual(scores["match_outside"], (1, 1))

    def test_unstructured_font_does_not_receive_parser_credit(self):
        scores = evaluate(example(), prediction(dict(form="كِتابُهُ", carrier=3)), "كتابه", "font")
        self.assertEqual(scores["carrier"], (1, 1))
        self.assertNotIn("role", scores)


class Statistics(unittest.TestCase):
    def test_document_confidence_intervals_and_floor(self):
        from quality_stats import Counts, compare

        docs = {}
        for i in range(20):
            pair = (Counts(), Counts())
            pair[0].add({"ambiguous_top3": (0 if i == 0 else 5, 5)})
            pair[1].add({"ambiguous_top3": (5, 5)})
            docs[str(i)] = pair
        result = compare("ambiguity", "editor", docs)
        self.assertEqual(result["candidate"]["rates"]["ambiguous_top3"], .95)
        self.assertIn("floor:ambiguous_top3", result["failures"])
        self.assertEqual(result, compare("ambiguity", "editor", dict(reversed(docs.items()))))
        self.assertAlmostEqual(result["delta"]["ambiguous_top3"], -.05)

    def test_empty_or_sparse_strata(self):
        from quality_stats import Counts, compare

        with self.assertRaises(ValueError):
            compare("partial", "editor", {})
        for n in (0, 1, 100):
            c = Counts()
            c.add({"match_partial": (n, n)})
            result = compare("partial", "editor", {"one": (c, c)})
            self.assertIn("sparse:match_partial", result["failures"])
            if not n:
                self.assertIsNone(result["candidate"]["rates"]["match_partial"])

    def test_macro_f1_and_significant_regression(self):
        from quality_stats import Counts, compare

        c, b = Counts(), Counts()
        c.add({"role:agent": (18, 19), "role:object": (0, 1), "role": (9, 10), "der": (2, 10)})
        b.add({"role:agent": (18, 18), "role:object": (2, 2), "role": (10, 10), "der": (0, 10)})
        result = compare("msa", "editor", {str(i): (c, b) for i in range(10)})
        self.assertAlmostEqual(result["candidate"]["rates"]["macro_role"], 9 / 19)
        self.assertIn("regression:der", result["failures"])
        self.assertIn("floor:macro_role", result["failures"])
