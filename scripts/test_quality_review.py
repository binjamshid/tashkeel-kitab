"""Independent annotation assembly controls. Only artificial examples."""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from quality_review import prepare, reconcile, finalize, canonical


def sentence():
    return dict(id="source-7", text="A ✦ 😀 بِهِ، بِهِ", split="blind", register="msa",
                doc="private-doc", work="private-work", edition="one", author="private-author",
                family="private-family", license="record")


def annotation():
    form = dict(form="بِهِ", carrier=0, role="preposition", state="none", sign="none", status="none",
                head="implicit", governor="none", cause="fixed", rationale="rule", segmentation=[1])
    return dict(construction="particle", mandatory=True, unresolved=False, oov=False, suffix=1,
                readings=[form], witness=None)


def answer(packet, reviewer, answers):
    return dict(schema=1, stage=packet["stage"], reviewer=reviewer, packet=packet["packet"], answers=answers)


class BlindReviewTests(unittest.TestCase):
    def setUp(self):
        self.sources = {s["id"]: s for s in [
            sentence() | dict(id="previous", text="حروف التدريب فقط", split="train"),
            sentence(),
        ]}
        self.packet, self.locations = prepare(self.sources)
        self.first = answer(self.packet, "left", {k: annotation() for k in self.locations})
        self.second = deepcopy(self.first) | {"reviewer":"right"}

    def test_packet_omits_catalog_training_and_candidates(self):
        value = canonical(self.packet)
        for excluded in ("private-", "source-7", "blind", "train", "التدريب", "answers", "reviewer"):
            self.assertNotIn(excluded, value)
        self.assertEqual([v["span"] for v in self.locations.values()], [[6,10], [12,16]])
        for w in self.locations.values():
            self.assertEqual(sentence()["text"][slice(*w["span"])], "بِهِ")

    def test_only_differences_can_be_adjudicated(self):
        self.second["answers"]["s1.w2"]["oov"] = True
        packet, _ = reconcile(self.sources, self.first, self.second)
        self.assertEqual(list(packet["differences"]), ["s1.w2"])
        self.assertNotIn("private-doc", canonical(packet))
        decision = answer(packet, "adjudication-1", {})
        with self.assertRaisesRegex(ValueError, "missing"):
            finalize(self.sources, self.first, self.second, decision)
        decision["answers"]["s1.w2"] = annotation() | dict(construction="clitic")
        corpus, gold, receipts = finalize(self.sources, self.first, self.second, decision)
        self.assertEqual(gold["s1.w2"]["construction"], "clitic")
        self.assertEqual(gold["s1.w1"]["construction"], "particle")
        self.assertEqual(receipts["disagreements"], 1)
        self.assertNotIn("reviewers", corpus["previous"])
        self.assertEqual(corpus["source-7"]["reviewers"], ["left","right"])
        self.assertNotIn("reviewers", self.sources["source-7"])
        self.second["answers"]["s1.w2"]["mandatory"] = False
        with self.assertRaisesRegex(ValueError, "wrong review packet"):
            finalize(self.sources, self.first, self.second, decision)

    def test_same_identity_or_changed_input_rejected_even_for_agreement(self):
        with self.assertRaisesRegex(ValueError, "different reviewer"):
            reconcile(self.sources, self.first, self.first)
        agreed, _ = reconcile(self.sources, self.first, self.second)
        self.assertFalse(agreed["differences"])
        self.sources["previous"]["edition"] = "changed"
        with self.assertRaisesRegex(ValueError, "wrong review packet"):
            reconcile(self.sources, self.first, self.second)

    def test_bad_carriers_missing_marks_and_incomplete_submissions(self):
        for mutate in [lambda a: a["answers"].pop("s1.w1"),
                       lambda a: a["answers"]["s1.w1"]["readings"][0].update(carrier=1),
                       lambda a: a["answers"]["s1.w1"]["readings"][0].update(form="بِهُ"),
                       lambda a: a["answers"]["s1.w1"].update(witness={"class":"verified"}),
                       lambda a: a.update(stage="draft")]:
            changed = deepcopy(self.second)
            mutate(changed)
            with self.assertRaises(ValueError):
                reconcile(self.sources, self.first, changed)

    def test_reconciliation_does_not_duplicate_witness_credit(self):
        witness = dict(**{"class":"partial"}, source="book", edition="copy", locator="p1",
                       span=[6,16], locus=[6,10], argument="contrast", variants=["one"])
        self.first["answers"]["s1.w1"]["witness"] = witness
        self.second["answers"]["s1.w2"]["witness"] = witness
        packet, _ = reconcile(self.sources, self.first, self.second)
        with self.assertRaisesRegex(ValueError, "duplicate witness"):
            finalize(self.sources, self.first, self.second,
                     answer(packet,"decision",{k: annotation() | dict(witness=witness) for k in self.locations}))

    def test_command_retains_incomplete_audit_and_never_overwrites(self):
        tool = Path(__file__).with_name("quality_review.py")
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            source = root/"input.jsonl"
            source.write_text("".join(canonical(v)+"\n" for v in self.sources.values()))
            packets = [root/k for k in ("blank", "a", "b", "comparison", "decision", "results")]
            blank, a, b, comparison, decision, results = packets
            def call(*args):
                return subprocess.run([sys.executable,"-B",tool,*args], capture_output=True)
            self.assertEqual(call("prepare",source,"--out",blank).returncode,0)
            self.assertEqual(json.loads(blank.read_bytes()),self.packet)
            self.assertEqual(call("prepare",source,"--out",blank).returncode,2)
            a.write_text(canonical(self.first))
            b.write_text(canonical(self.second))
            self.assertEqual(call("compare",source,a,b,"--out",comparison).returncode,0)
            decision.write_text(canonical(answer(json.loads(comparison.read_bytes()),"vote",{})))
            result = call("finish",source,a,b,decision,"--out",results)
            self.assertEqual(result.returncode,1)
            self.assertTrue(json.loads(result.stdout)["failures"])
            self.assertNotIn("private",result.stdout.decode())
            self.assertEqual(len((results/"gold.jsonl").read_text().splitlines()),2)
            self.assertEqual(call("finish",source,a,b,decision,"--out",results).returncode,2)
