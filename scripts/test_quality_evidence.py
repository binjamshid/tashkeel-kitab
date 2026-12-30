"""Disposable receipts exercise validation only. No synthetic release claims."""

import csv
import json
from pathlib import Path
import tempfile
import unittest

from quality_data import digest
from quality_evidence import MINIMUMS, REGISTER, performance, register, validate, validate_row

COMMIT = "1" * 40


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for name in ("artifact", "fixture", "proof"):
            (self.root / name).write_text("synthetic-" + name)
        self.row = dict(gate="END", state="passed", commit=COMMIT, utc="2025-01-01T00:00:00Z",
                        artifact_sha256=digest(self.root / "artifact"), fixture_digest=digest(self.root / "fixture"),
                        reviewer="review", target_os_host_locale="synthetic", command_or_steps="fixture",
                        defect_retest="none", expected_actual_count="9/9/9")
        self.receipt = dict(schema=1, gate="END", commit=COMMIT, artifact="artifact", fixture="fixture",
                            proof=dict(path="proof", sha256=digest(self.root / "proof")),
                            cases={k: dict(expected=1, actual=1, passed=1) for k in MINIMUMS["END"]})

    def check(self, **changes):
        path = self.root / "evidence.json"
        path.write_text(json.dumps(self.receipt))
        validate_row(self.row | {"evidence": path.name + "#" + digest(path)} | changes, self.root, COMMIT)

    def test_canonical_pending_register_stays_open(self):
        report = validate(REGISTER, COMMIT)
        self.assertEqual(len(report["failures"]), 21)
        self.assertEqual(set(report["failures"]), {k + ":pending" for k in MINIMUMS})

    def test_missing_duplicate_and_unknown_gate(self):
        fields, rows = register(REGISTER)
        path = self.root / "candidate.tsv"
        for last in ([], [rows["APP"]], [rows["APP"] | {"gate": "other"}]):
            with path.open("w") as stream:
                writer = csv.DictWriter(stream, fields, delimiter="\t")
                writer.writeheader()
                writer.writerows(list(rows.values())[:-1] + last)
            with self.assertRaisesRegex(ValueError, "21 distinct"):
                validate(path, COMMIT)

    def test_tampering_and_missing_evidence(self):
        self.check()
        for changes in (dict(commit="2" * 40), dict(expected_actual_count="0/0/0"), dict(reviewer=""),
                        dict(state="failed"), dict(utc="2999-01-01T00:00:00Z"), dict(artifact_sha256="3" * 64)):
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                self.check(**changes)
        path = self.root / "proof"
        path.write_text("changed")
        with self.assertRaisesRegex(ValueError, "digest"):
            self.check()
        path.unlink()
        with self.assertRaises(FileNotFoundError):
            self.check()

    def test_missing_scenario_failed_or_skipped(self):
        cases = self.receipt["cases"]
        for value in (0, 2, True):
            cases["carrier"]["passed"] = value
            with self.assertRaises(ValueError):
                self.check()
        del cases["carrier"]
        with self.assertRaisesRegex(ValueError, "missing scenario"):
            self.check(expected_actual_count="8/8/8")

    def test_outside_bundle_rejected(self):
        self.receipt["artifact"] = str(REGISTER)
        with self.assertRaisesRegex(ValueError, "relative"):
            self.check()

    def test_timing_denominators_and_thresholds(self):
        shared = dict(target="synthetic", cold_ms=[10] * 30, warm_ms=[20] * 1000)
        keyboard = dict(shared, surface="keyboard")
        editor = dict(shared, surface="editor", words=250)
        font = dict(shared, surface="font", baseline_ms=[16] * 1000)
        performance([keyboard, editor, font])
        for changes in (dict(cold_ms=[]), dict(warm_ms=[1] * 999), dict(warm_ms=[51] * 1000),
                        dict(warm_ms=[float("inf")] * 1000)):
            with self.assertRaises(ValueError):
                performance([keyboard | changes, editor, font])
        with self.assertRaises(ValueError):
            performance([keyboard, editor, font | {"baseline_ms": [15] * 1000}])
        with self.assertRaises(ValueError):
            performance([keyboard, editor])

    def test_quran_fixture_requires_pinned_numbered_text(self):
        from train_context import verse_rows
        with self.assertRaisesRegex(ValueError, "numbered Tanzil"):
            verse_rows(self.root / "fixture")
