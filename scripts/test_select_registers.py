"""No training data or torch runtime is needed for the eligibility controls."""
from hashlib import sha256
import json
from pathlib import Path
import tempfile
import unittest

import numpy as np
from select_registers import BYTE_COUNT, average, dominates, inputs, score, verify_runtime


class RegisterSelectionTests(unittest.TestCase):
    def test_each_register_must_improve_all_the_protected_counts(self):
        a = dict(words=80,letters=200,wrong=16,ending_errors=8,correct_kasra=12,excess_kasra=3)
        b = dict(a,wrong=9,ending_errors=5,excess_kasra=2)
        prior = dict(modern=a,classical=a)
        current = dict(modern=b,classical=b)
        self.assertTrue(dominates(current,prior))
        self.assertLess(score(current),score(prior))
        for key,bad in (("correct_kasra",11),("excess_kasra",4),("ending_errors",8),("wrong",17)):
            changed = current | {"classical":b | {key:bad}}
            self.assertLess(score(changed),score(prior))
            self.assertFalse(dominates(changed,prior))
        with self.assertRaisesRegex(ValueError,"budget"):
            dominates(current | dict(modern=b | dict(words=81)),prior)
        with self.assertRaisesRegex(ValueError,"both"):
            dominates(dict(modern=b),prior)

    def test_native_replay_must_match_both_corpora_models_and_counts(self):
        before = dict(words=80, letters=200, wrong=16, ending_errors=8, correct_kasra=12, excess_kasra=3)
        after = dict(before, wrong=9, ending_errors=5, excess_kasra=2)

        def fit(name, row):
            rates = dict(classical=row, modern=row)
            return dict(name=name, metrics=rates, overlap=rates, eligible=name != "previous",
                        sha256=sha256(name.encode()).hexdigest())
        old, new = fit("previous", before), fit("last-pair", after)
        replay = dict(schema=1, selected=new, comparisons=[old, new],
                      validation_sha256="a"*64, reserved_sha256="b"*64)

        def output(row):
            return dict(rows=80, numerator=dict(last=80-row["ending_errors"], der=row["wrong"],
                        wer=row["ending_errors"]+1, correct_kasra=row["correct_kasra"],
                        excess_kasra=row["excess_kasra"]),
                        denominator=dict(last=80, der=200, wer=80, correct_kasra=80, excess_kasra=80))
        def trial(source):
            pins = dict(prior_sentence=old["sha256"], sentence=new["sha256"], corpus=source,
                        reference="c"*64, font="c"*64, probe="d"*64, scorer="e"*64, syntax="f"*64)
            return dict(mode="editor", sha256=pins, baseline=output(before), candidate=output(after),
                        ending_changes=dict(both_incorrect=4, both_correct=71, recovered=4, lost=1))

        classical = trial("a"*64)
        modern = trial("b"*64)
        self.assertEqual(verify_runtime(replay, classical, modern), new["sha256"])
        for field in ("sentence", "prior_sentence", "probe", "scorer", "font", "syntax", "corpus"):
            changed = trial("b"*64)
            changed["sha256"][field] = "9"*64
            with self.assertRaisesRegex(ValueError, "identity"):
                verify_runtime(replay, classical, changed)
        for field, value in (("correct_kasra", 11), ("excess_kasra", 4), ("wer", 10), ("der", 18), ("last", 71)):
            changed = trial("a"*64)
            changed["candidate"]["numerator"][field] = value
            with self.assertRaises(ValueError):
                verify_runtime(replay, changed, modern)
        changed = trial("b"*64)
        changed["ending_changes"]["lost"] = 0
        with self.assertRaisesRegex(ValueError, "paired"):
            verify_runtime(replay, classical, changed)
        with self.assertRaises(ValueError):
            verify_runtime(replay, classical, classical)

    def test_blending_preserves_layout_and_rejects_wrong_family(self):
        size = (BYTE_COUNT-8)//2
        def build(number):
            return b"TKBIDI01"+np.full(size,number,dtype="<f2").tobytes()
        a,b = build(0),build(4)
        self.assertEqual(average([a,b],[1,3]),build(3))
        with self.assertRaisesRegex(ValueError,"layout"):
            average([b"TKKEYS03"+a[8:]],[1])
        with self.assertRaisesRegex(ValueError,"nonfinite"):
            average([build(float("inf"))],[1])
        with self.assertRaisesRegex(ValueError,"blend"):
            average([a,b],[0,2])

    def test_refuse_an_unrelated_fit_a_missing_export_and_validation_drift(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            old,new = root/"old",root/"new"
            old.mkdir()
            new.mkdir()
            validation,reserved = root/"one",root/"two"
            validation.write_bytes(b"one")
            reserved.write_bytes(b"two")
            data = b"TKBIDI01" + bytes(BYTE_COUNT-8)
            sha = sha256(data).hexdigest()
            config = dict(train_sha256="train",validation_sha256=sha256(b"one").hexdigest(),
                          secondary=dict(held_sha256=sha256(b"two").hexdigest()),epochs=3)
            (old/"config.json").write_text(json.dumps(config))
            (old/"selected.json").write_text(json.dumps(dict(epoch=1,sha256=sha)))
            (old/"epoch-1.bin").write_bytes(data)
            (new/"config.json").write_text(json.dumps(config | dict(initial_sha256="unrelated")))
            def collect():
                return list(inputs(old,new,validation,reserved))
            with self.assertRaisesRegex(ValueError,"initialization"):
                collect()
            (new/"config.json").write_text(json.dumps(config | dict(initial_sha256=sha)))
            (new/"epochs.json").write_text(json.dumps([dict(epoch=i,sha256=sha) for i in [1,2,3]]))
            with self.assertRaises(FileNotFoundError):
                collect()
            for i in [1,2,3]:
                (new/f"epoch-{i}.bin").write_bytes(data)
            self.assertEqual(len(collect()), 10)
            reserved.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError,"validation source"):
                collect()
