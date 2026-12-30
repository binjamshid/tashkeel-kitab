"""Focused checks for supplementary training and context boundaries."""

import json
import tempfile
import unittest
from pathlib import Path

import numpy as np
from build_font import ARABIC_LETTERS, DIAC_CLASSES, parse_word
from case_grammar import GRAMMAR_SHA, SOURCE_SHA, classify
from context_cases import SENSE_CASES
from port_font import load_case_model
from refine_context import encode, learn_readings, learn_roles, pronoun_readings
from sense_rules import sense_readings, with_senses
from sequence_grammar import (
    SEQUENCE_SHA,
    resolve_conditionals,
    sequence_endings,
    vocabulary,
)


class TrainingTests(unittest.TestCase):
    def test_no_gold(self):
        # Predictions cannot stand in for an unvocalized training reference.
        with self.assertRaisesRegex(ValueError, "vocalized"):
            encode([[("من", ("", ""), ("ِ", "ْ"))]])

    def test_partial_model(self):
        prior = {"source": SOURCE_SHA, "grammar": GRAMMAR_SHA, "changes": [1], "guards": [1], "governors": {}}
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.json"
            path.write_text(json.dumps(prior))
            self.assertEqual(load_case_model(path), prior)
            for seq in (None, {}, {"grammar": "old"}, {"grammar": SEQUENCE_SHA}):
                with self.subTest(sequence=seq), self.assertRaises(ValueError):
                    path.write_text(json.dumps(dict(prior, sequence=seq)))
                    load_case_model(path)

    def test_context_does_not_cross_segments(self):
        prep = ("في", ("ِ", ""), ("ِ", ""))
        noun = ("قلم", ("َ", "َ", "ٍ"), ("َ", "َ", "ٌ"))

        def predict(rows):
            data, words, readings = encode(rows)
            labels = np.arange(len(words))
            eligible = np.array([w == "قلم" for w in words])
            endings = np.array([DIAC_CLASSES.index(r[-1]) if r else 0 for r in readings])
            roles = learn_roles(data, labels, endings, eligible)
            readings = list(learn_readings(data, words, readings, labels, eligible))
            return roles, readings

        self.assertEqual(predict([[prep], [noun]] * 15), ([], []))
        roles, readings = predict([[prep, noun]] * 15)
        self.assertIn(([1], 2, [], "ٍ"), roles)
        self.assertIn(("قلم", "في", "", [(2, "ٍ")]), readings)

    def test_case_harmony_requires_suffix_evidence(self):
        rows = []
        for word in ("كتابه", "وجه", "الفقه", "إله"):
            for vowel in ("ُ", "ِ"):
                marks = ("",) * (len(word) - 2) + (vowel, vowel)
                rows.extend([[(word, marks, marks)]] * 6)
        self.assertEqual(pronoun_readings(*encode(rows)), {"كتابه": "ُ"})


class AgreementTests(unittest.TestCase):
    def test_conditional_requires_an_answer(self):
        lex = vocabulary({})
        for text, expected in [
            ("من طلب العلم", ("particle", "ِ", "ِ")),
            ("من طلب العلم نجح", ("conditional", "َ", "َ")),
            ("من كتب الفقه", ("particle", "ِ", "ِ")),
            ("من كتب المقال نجح", ("conditional", "َ", "َ")),
        ]:
            with self.subTest(text=text):
                tags = [classify(w, lex) for w in text.split()]
                resolve_conditionals(tags)
                self.assertEqual((tags[0].kind, *list(sequence_endings(tags))[1:3]), expected)


class SenseTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = list(sense_readings())
        cls.index = {(w, left, right): dict(diff) for w, left, right, diff in cls.rows}

    def test_contrasts_and_carriers(self):
        for cue, expected in [
            ("رفع الحارس", "الْعَلَمَ"), ("وأحرق الجندي", "الْعَلَمَ"),
            ("لوحت الطالبة", "بِالْعَلَمِ"), ("رفرف", "الْعَلَمُ"),
            ("طلب الطالب", "الْعِلْمَ"), ("فأنشد المعلم", "الشِّعْرَ"),
            ("يمشط الحلاق", "الشَّعْرَ"), ("مشطت الفتاة", "الشَّعْرَ"),
            ("حضر", "الْمَلِك"), ("مقاليد", "الْمُلْك"),
            ("يسدد العميل", "الدَّيْنَ"), ("تعاليم", "الدِّين"),
        ]:
            with self.subTest(cue=cue):
                word, marks = parse_word(expected)
                positions = range(len(word) - 3, len(word) if marks[-1] else len(word) - 1)
                self.assertEqual(self.index[word, cue, ""], {i: marks[i] for i in positions})
        self.assertEqual(self.index["ويلوح", "", "بالعلم"], {1: "ُ", 2: "َ", 3: "ِّ"})
        self.assertEqual(self.index["الشعر", "", "المجعد"], {2: "َّ", 3: "ْ"})
        self.assertEqual(self.index["الشعر", "", "العمودي"], {2: "ِّ", 3: "ْ"})
        self.assertEqual(self.index["الدين", "", "الحنيف"], {2: "ِّ", 3: ""})

    def test_bounded_evidence(self):
        self.assertTrue(self.rows)
        self.assertEqual(len(self.rows), len(self.index))
        for word, left, right, diff in self.rows:
            self.assertNotEqual(bool(left), bool(right))
            self.assertLessEqual(len(left.split()), 2)
            self.assertLessEqual(len(right.split()), 1)
            self.assertFalse(set(word + left.replace(" ", "") + right) - set(ARABIC_LETTERS))
            self.assertTrue(diff)
            for position, mark in diff:
                self.assertIn(position, range(len(word)))
                self.assertIn(mark, DIAC_CLASSES)
        for word, cue in [("العلم", "الحارس"), ("العلم", "في"), ("الدين", "على"),
                          ("الشعر", "رأى"), ("الملك", "ورث"), ("العلم", "رفع")]:
            self.assertNotIn((word, cue, ""), self.index)
        for word, cue in [("العلم", "طلب"), ("الشعر", "مشط"), ("الدين", "سدد")]:
            self.assertNotIn(len(word) - 1, self.index[word, cue, ""])

    def test_prior_and_guard_coverage(self):
        sequence = dict(grammar=SEQUENCE_SHA, labels={"العلم": 1}, coarse=[0, 1],
                        readings=[], roles=[], phrases=[], pronouns={})
        prior = dict(sequence=sequence, governors={}, changes=[["العلم", "الحارس", "", [[1, "ْ"]]]],
                     guards=[["العلم", "رفع الحارس", "", [[1, ""]]]])
        verse = [("رفع", ("",) * 3), ("الحارس", ("",) * 6), ("العلم", ("",) * 5)]
        result = with_senses(prior, [verse])
        self.assertIs(result["sequence"], sequence)
        self.assertEqual(len(prior["changes"]), 1)
        self.assertEqual(result["changes"][-1], prior["changes"][0])
        first = next(diff for w, l, r, diff in result["changes"] if w == "العلم" and l == "رفع الحارس")
        self.assertEqual(dict(first), {1: "ْ", 2: "َ", 3: "َ", 4: "َ"})
        guards = {w: dict(diff) for w, _, _, diff in result["guards"]}
        self.assertEqual(guards["العلم"], {1: "", 2: "", 3: "", 4: ""})
        with self.assertRaisesRegex(ValueError, "sequence"):
            with_senses({}, [verse])
        with self.assertRaisesRegex(ValueError, "previous lock"):
            with_senses(prior, [])

    def test_shaping_examples_preserve_typed_marks(self):
        self.assertTrue(SENSE_CASES)
        marked = 0
        for raw, full in SENSE_CASES:
            with self.subTest(raw=raw):
                for token, expected in zip(raw.split(), full.split(), strict=True):
                    word, typed = parse_word(token)
                    spelling, proposed = parse_word(expected)
                    self.assertEqual(word, spelling)
                    for supplied, output in zip(typed, proposed, strict=True):
                        if supplied:
                            marked += 1
                            self.assertEqual(supplied, output)
        self.assertGreater(marked, 0)


class CorpusTests(unittest.TestCase):
    def test_unvocalized_overlap_and_duplicates(self):
        from filter_prose import clean_lines

        held = ["أَضَاءَتِ الشَّمْسُ عَلَى قِمَّةِ الجَبَلِ"]
        keep = "خَرَجَ الأَطْفَالُ إِلَى حَدِيقَةِ الحَيِّ"
        rows = ["ثم اضاءت الشمس علي قمه الجبل صباحا", keep, "خرج الأطفال الى حديقة الحي", "كتب الطالب"]
        self.assertEqual(list(clean_lines(rows, held)), [keep])

    def test_news_excludes_only_aligned_words(self):
        from filter_prose import news_segments

        self.assertEqual(list(news_segments(["هُوَ كَتَبَ/كُتُبُ ، قَلَم/حِبْر التِّلْمِيذ"])), ["هو كتب", "التلميذ"])


class InflectionInType(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.vocab = vocabulary({})

    def readings(self, text):
        return list(sequence_endings([classify(form, self.vocab) for form in text.split()]))

    def test_diptotes_recover_kasra_only_in_construct_or_with_article(self):
        for noun in ("مساجد", "مدارس", "مصابيح", "حدائق", "متاحف", "مواعيد", "مشاريع", "شوارع", "صحائف"):
            for prep in ("في", "إلى", "على", "من", "عن"):
                self.assertEqual(self.readings(f"{prep} {noun}")[-1], "َ", (prep, noun))
                self.assertEqual(self.readings(f"{prep} ال{noun}")[-1], "ِ", (prep, noun))
                self.assertEqual(self.readings(f"{prep} {noun} المدينة")[-2], "ِ", (prep, noun))
            self.assertEqual(self.readings("في " + noun + " كثيرة")[-2:], ["َ", "ٍ"], noun)
            for prefix in ("ب", "ل", "وب", "فل"):
                self.assertEqual(self.readings(prefix+noun)[0], "َ", noun)
                self.assertEqual(self.readings(prefix+noun+" المدينة")[0], "ِ", noun)
        for ordinary in ("أوقات", "مقالات", "مهرجان", "أصحاب", "بساتينهم"):
            self.assertNotIn(classify(ordinary, self.vocab).kind, ("restricted_plural", "attached_restricted"))

    def test_short_copula_still_supplies_its_lexical_context(self):
        from train_context import protect_verses
        sequence = ({}, [0], {}, {})
        for copula in ["كان", "يكن", "تكن"]:
            verse = [(copula, ("",)*3), ("كلمة", ("",)*4)]
            changes = [("كلمة", ":kana", "", [(0, "َ")])]
            guards = protect_verses([verse], self.vocab, changes, sequence=sequence)
            locked = {w: dict(marks) for w, _, _, marks in guards}
            self.assertEqual(locked.get("كلمة", {}).get(0), "", copula)

    def test_linking_after_a_jussive_keeps_the_predicate_state(self):
        for verb in ("يكن", "تكن", "يكتب", "يفهم"):
            self.assertEqual(self.readings("لم " + verb)[1], "ْ", verb)
            for target in ("الطالب", "الذي", "المدرسة"):
                self.assertEqual(self.readings("لم " + verb + " " + target)[1], "ِ", (verb, target))
            self.assertEqual(self.readings("لم " + verb + " خالد")[1], "ْ")
        self.assertEqual(self.readings("لم يكن الطالب غائبا")[2], "ُ")


class ReproducibleClasses(unittest.TestCase):
    def test_parallel_host_does_not_change_seeded_classes(self):
        from unittest.mock import patch
        from threadpoolctl import threadpool_info, threadpool_limits
        from refine_context import KMeans, contexts
        rng = np.random.default_rng(51)
        alphabet = "ابتثجحخدذرزسشصضطظعغفقكلمنهو"
        words = [""] + ["م" + a + b for a in alphabet for b in alphabet]
        forms = np.tile(np.arange(len(words), dtype=np.uint32), 18)
        rng.shuffle(forms)
        gold = rng.integers(0, 8, len(forms), dtype=np.uint32)
        data = (forms, gold, gold)
        endings = np.arange(8)
        observed = []
        original = KMeans.fit
        def fitting(instance, *args, **kwargs):
            observed.append([pool["num_threads"] for pool in threadpool_info()
                             if pool["user_api"] in ("blas", "openmp")])
            return original(instance, *args, **kwargs)
        with patch.object(KMeans, "fit", fitting), threadpool_limits(limits=3):
            before = threadpool_info()
            first = contexts(data, words, endings, {})
            second = contexts(data, words, endings, {})
            self.assertEqual(threadpool_info(), before)
        self.assertEqual(len(observed), 4)
        self.assertTrue(all(n == 1 for pools in observed for n in pools), observed)
        np.testing.assert_array_equal(first[0], second[0])
        self.assertEqual(first[1], second[1])


if __name__ == "__main__":
    unittest.main()
