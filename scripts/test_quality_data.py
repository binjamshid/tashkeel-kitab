"""Negative controls for split and occurrence integrity."""

import tempfile
from pathlib import Path
import unittest

from quality_data import MIN_SENTENCES, audit, decode, indexed
from quality_score import score
from test_quality_score import example, prediction


def row(key, text, split="blind"):
    return dict(id=key, text=text, split=split, doc=key, author=key, work=key, edition=key,
                family=key, register="msa", license="synthetic", reviewers=["r1", "r2"], adjudication="a")


class DataTests(unittest.TestCase):
    def test_duplicate_key_row_and_missing_inputs(self):
        with self.assertRaises(ValueError):
            decode('{"id":1,"id":2}')
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "test"
            with self.assertRaises(FileNotFoundError):
                indexed(path)
            for bad in ("", '{}', '{"id":"o"}\n{"id":"o"}', '{"id":"x","v":NaN}'):
                path.write_text(bad)
                with self.assertRaises((KeyError, ValueError)):
                    indexed(path)

    def test_edition_work_family_or_author_overlap(self):
        for field in ("edition", "work", "family", "author", "doc"):
            test = row("s", "كتابه") | {field: "t"}
            report = audit({"s": test, "t": row("t", "قلمه", "train")})
            self.assertEqual(report["overlaps"][field], 1)

    def test_normalized_duplicates_and_windows(self):
        held = row("s", "أَضَاءَتِ الشَّمْسُ عَلَى قِمَّةِ الجَبَلِ")
        for text, axis in (("اضاءت الشمس علي قمه الجبل", "normalized"),
                           ("ثم اضاءت الشمس علي قمه الجبل صباحا", "five_token")):
            report = audit({"s": held, "t": row("t", text, "calibration")})
            self.assertEqual(report["overlaps"][axis], 1)
        self.assertIn("sparse:msa", report["failures"])

    def test_paired_challenge_never_inflates_count(self):
        base = row("s", "كتابه")
        derived = base | dict(split="challenge", id="c", parent="s", text="كتابُه", variant="typed")
        report = audit({"s": base, "c": derived})
        self.assertEqual(report["blind"]["msa"], 1)
        self.assertFalse(any(report["overlaps"].values()))
        with self.assertRaises(ValueError):
            audit({"s": base, "c": derived | {"work": "other"}})
        with self.assertRaises(ValueError):
            audit({"s": base | {"reviewers": ["r1", "r1"]}})

    def test_missing_duplicate_and_sparse_occurrences(self):
        corpus = {"s": row("s", "كتابه كتابه")}
        critical = dict.fromkeys(MIN_SENTENCES, ["noun"])
        gold = {"o": example(), "o2": example(id="o2", span=[6, 11])}
        answers = {"o": prediction(), "o2": prediction(id="o2")}

        def check(g, p):
            return score(corpus, g, p, p, critical, "editor", "sentence")

        self.assertIn("sparse:msa:noun", check(gold, answers)["failures"])
        with self.assertRaisesRegex(ValueError, "duplicate occurrence"):
            check(gold | {"o2": example(id="o2")}, answers)
        with self.assertRaisesRegex(ValueError, "missing or extra"):
            check(gold, {"o": prediction()})
        with self.assertRaisesRegex(ValueError, "misaligned"):
            check({"o": example()}, {"o": prediction()})

    def test_synthetic_join_through_all_denominators(self):
        # Unique opaque strings exercise arithmetic only. They are not Arabic gold.
        from quality_data import SPLITS
        from test_quality_score import reading
        import json

        corpus, gold, predictions = {}, {}, {}
        reference = dict(source="control", edition="one", locator="location", span=[0, 5],
                         locus=[1, 2], argument="point", variants=["first"])
        alphabet = "بتثجحخدذرزسشصضطظعغفقكلمن"
        for register, n in MIN_SENTENCES.items():
            for j in range(n + 100):
                number = len(corpus)
                key = f"s{number}"
                text = "".join(alphabet[number // len(alphabet) ** power % len(alphabet)]
                               for power in range(3)) + "به"
                corpus[key] = row(key, text) | dict(register=register, doc=f"{register}.{(j // 5) % 12}")
                form = text[0] + "َ" + text[1:4] + ("ِ" if j % 2 else "") + "هُ"
                first = reading(form, state="gen")
                options = [first] if j < n else [first, first | {"role": "other"}]
                kind = ["partial", "verified", "conflict", "outside", "unavailable"][j % 5]
                witness = {"class": kind}
                if kind in ("partial", "verified"):
                    witness.update(reference)
                gold[key] = example(id=key, sentence=key, readings=options, witness=witness, unresolved=j >= n)
                predictions[key] = prediction(first, id=key, witness=witness, confidence=.5 if j >= n else .99,
                                              abstain="ambiguous" if j >= n else None)
        for i, split in enumerate(sorted(SPLITS - {"blind", "challenge"})):
            corpus[split] = row(split, alphabet[i], split)
        corpus["derived"] = corpus["s0"] | dict(id="derived", split="challenge", parent="s0",
                                                variant="punctuation", text=corpus["s0"]["text"] + "!")
        gold["derived"] = gold["s0"] | dict(id="derived", sentence="derived")
        predictions["derived"] = predictions["s0"] | dict(id="derived")
        report = score(corpus, gold, predictions, predictions, dict.fromkeys(MIN_SENTENCES, ["noun"]),
                       "editor", "sentence")
        self.assertEqual(report["failures"], [])
        self.assertEqual(report["comparisons"]["msa"]["candidate"]["rows"], 1000)
        self.assertEqual(report["comparisons"]["ambiguity"]["candidate"]["rows"], 500)
        json.dumps(report, allow_nan=False)
