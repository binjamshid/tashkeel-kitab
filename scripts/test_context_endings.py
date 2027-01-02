"""Focused checks of agreement and of the letter positions reserved by GSUB."""

import unittest

from case_grammar import Word, classify, context_tag
from sequence_grammar import (
    agreement_rules,
    index_sequence,
    lexical_readings,
    resolve_conditionals,
    sequence_endings,
    vocabulary,
)
from train_context import protect_verses


class EndingsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.words = vocabulary({})
        cls.readings = list(lexical_readings())

    def endings(self, text):
        tags = [classify(w, self.words) for w in text.split()]
        resolve_conditionals(tags)
        return list(sequence_endings(tags))

    def test_attached_prepositions_and_diptotes(self):
        for word in ("بأحمد", "لإبراهيم", "وبزينب", "فبمريم", "بدمشق"):
            with self.subTest(word=word):
                self.assertEqual(self.endings("مررت " + word)[-1], "َ")
        self.assertEqual(self.endings("سافرت إلى بغداد")[-1], "َ")
        self.assertEqual(self.endings("في مسائل")[-1], "َ")
        self.assertEqual(self.endings("في مسائل الدرس")[-2:], ["ِ", "ِ"])
        self.assertEqual(self.endings("في المسائل")[-1], "ِ")
        self.assertEqual(self.endings("جاء أحمد")[-1], "ُ")

    def test_mood_and_connection(self):
        for text, expected in [
            ("لم يكتب", ["ْ"]),
            ("ولم يفهم", ["ْ"]),
            ("لم يشرح المعلم النص", ["ِ", "ُ", "َّ"]),
            ("لم يجلس الضيف", ["ِ", "ُ"]),
            ("لم يفتح خالد الباب", ["ْ", "ٌ", "َ"]),
            ("لن يكتب الطالب الدرس", ["َ", "ُ", "َ"]),
            ("كي يدرس", ["َ"]),
            ("أن يحفظ", ["َ"]),
            ("لم يكتبوا", [""]),
            ("لم يعيد", [""]),
            ("لم ير", [""]),
        ]:
            with self.subTest(text=text):
                self.assertEqual(self.endings(text)[1:], expected)

    def test_predicates_and_agreement(self):
        self.assertEqual(self.endings("كانت المعلمة نشيطة")[1:], ["ُ", "ً"])
        self.assertEqual(self.endings("كانت المعلمات نشيطات")[1:], ["ُ", "ٍ"])
        self.assertEqual(self.endings("كانت المدرسة حديقة العلم")[1:], ["ُ", "َ", "ِ"])
        self.assertEqual(self.endings("إن المعلمات نشيطات")[1:], ["ِ", "ٌ"])
        self.assertEqual(self.endings("رأيت الباحثات المجتهدات")[1:], ["ِ", "ِ"])
        self.assertEqual(self.endings("رأيت الأصوات")[1:], ["َ"])
        self.assertEqual(self.endings("جاء المعلم ثم رأيت المعلم")[1::3], ["ُ", "َ"])
        self.assertEqual(self.endings("في كتاب الطالب")[1:], ["ِ", "ِ"])
        self.assertEqual(self.endings("هذا كتاب الطالب")[1:], ["ُ", "ِ"])
        self.assertEqual(list(sequence_endings([Word("passive"), Word("patient")])), ["", "ُ"])

    def test_structural_nun_is_independent_of_case_vowels(self):
        lexical = {w: dict(diff) for w, left, right, diff in self.readings if not left and not right}
        for w, mark in [
            ("المعلمان", "ِ"), ("الطبيبتان", "ِ"), ("الطالبتين", "ِ"),
            ("المهندسون", "َ"), ("المعلمون", "َ"),
        ]:
            with self.subTest(word=w):
                self.assertEqual(lexical.get(w, {}).get(len(w) - 1), mark)
        for w in ("الطالبين", "القانون", "البرهان", "العيون"):
            self.assertNotIn(w, lexical)

    def test_carriers_and_suffix_harmony(self):
        lexical = {(w, left): dict(diff) for w, left, right, diff in self.readings if not right}
        for previous, word, changes in [
            ("المعلم", "مجتهدا", {4: "ً"}),
            ("الباحث", "مفيدا", {3: "ً"}),
            ("رأيت", "معلما", {3: "ً"}),
            ("قرأت", "كتابه", {3: "َ", 4: "ُ"}),
            ("في", "قصته", {2: "ِ", 3: "ِ"}),
            ("عن", "صديقه", {3: "ِ", 4: "ِ"}),
            ("جاء", "معلمه", {3: "ُ", 4: "ُ"}),
            ("رأيت", "طالباته", {5: "ِ", 6: "ِ"}),
        ]:
            with self.subTest(previous=previous, word=word):
                cue = ":" + context_tag(classify(previous, self.words).kind)
                self.assertEqual(lexical.get((word, cue)), changes)

    def test_guard_recomputation_covers_lexical_and_grammatical_changes(self):
        # Synthetic conflicts, deliberately unrelated to the numbered reference.
        words = ["ولم", "يفهم", "الطبيبان", "بأحمد"]
        verse = [(w, ("",) * len(w)) for w in words]
        empty = index_sequence(dict(labels={}, coarse=[0], roles=[], readings=[]))
        guards = protect_verses([verse], self.words, self.readings, sequence=empty)
        locks = {w: dict(diff) for w, _, _, diff in guards}
        for w in words[1:]:
            self.assertEqual(locks.get(w, {}).get(len(w) - 1), "")

    def test_referenced_classes_exist_in_untrained_grammar(self):
        kinds = {w.kind for w in self.words.values()}
        kinds.update(("other", "passive", "coordinated", "attached_prep", "conditional"))
        for rule in agreement_rules():
            for group in (rule.current, rule.right, getattr(rule, "next_kind", "")):
                self.assertFalse(set(group.split()) - kinds, rule)


if __name__ == "__main__":
    unittest.main()
