"""Negative controls for the simulator receipt. No Xcode launch or device mutation."""
import json
from pathlib import Path
import tempfile
import unittest

import verify_simulator as proof


class SimulatorEvidenceTests(unittest.TestCase):
    def setUp(self):
        self.device = dict(deviceName="iPhone Air", platform="iOS Simulator", osVersion="27.2", deviceId="example")
        self.summary = dict(devicesAndConfigurations=[{"device": self.device}], result="Passed",
                            totalTestCount=2, passedTests=2, failedTests=0, skippedTests=0, expectedFailures=0,
                            testFailures=[])
        self.cases = {"Group/testOne()", "Group/testTwo()"}
        self.nodes = [dict(nodeType="Test Case", result="Passed", nodeIdentifier=k) for k in sorted(self.cases)]

    def validate(self):
        report = dict(devices=[self.device], testNodes=[dict(nodeType="Test Suite", children=self.nodes)])
        return proof.validate(self.summary, report, "example", "iPhone Air", "27.2", self.cases)

    def test_refuse_missing_duplicate_or_other_runtime(self):
        d = dict(name="iPhone Air", isAvailable=True, udid="device")
        key = "com.apple.CoreSimulator.SimRuntime.iOS-27-2"
        def resolve(devices):
            return proof.existing_device(dict(devices=devices), "iPhone Air", "27.2")
        self.assertEqual(resolve({key:[d]}), "device")
        for data in ({}, {key:[d,d]}, {key:[d | dict(isAvailable=False)]}, {key+"-1":[d]}):
            with self.assertRaises(ValueError):
                resolve(data)

    def test_inventory_matches_sources_and_isolates_performance(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for bucket in ("Tests","UITests"):
                target = root/bucket
                target.mkdir()
                (target/(bucket+"Tests.swift")).write_text("    @MainActor\n    func testRoundTrip() async throws {}\n")
            (root/"Tests/OfflinePerformanceTests.swift").write_text("func testTiming() throws {}\n")
            _, ordinary = proof.inventory(root,False)
            _, profile = proof.inventory(root,True)
            self.assertEqual(len(ordinary),2)
            self.assertEqual(profile,{"OfflinePerformanceTests/testTiming()"})
            (root/"Tests/MoreTests.swift").write_text("// Missing")
            with self.assertRaisesRegex(ValueError,"Empty"):
                proof.inventory(root,False)

    def test_repeating_a_passing_test_cannot_hide_a_missing_test(self):
        self.assertEqual(self.validate(), sorted(self.cases))
        self.nodes[1] = self.nodes[0]
        with self.assertRaisesRegex(ValueError, "repeated"):
            self.validate()

    def test_wrong_device_and_misreported_results_are_refused(self):
        self.device["deviceId"] = "other"
        with self.assertRaisesRegex(ValueError, "Wrong"):
            self.validate()
        self.device["deviceId"] = "example"
        self.summary["skippedTests"] = 1
        with self.assertRaisesRegex(ValueError, "skipped"):
            self.validate()
        self.summary["skippedTests"] = 0
        self.nodes[0]["result"] = "Failed"
        with self.assertRaisesRegex(ValueError, "passing"):
            self.validate()

    def test_timing_samples_require_measured_memory_and_recomputed_percentiles(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            entries = []
            for surface, size in [("keyboard",3), ("editor",250)]:
                filename = surface+".json"
                m = dict(resident_bytes=200, peak_resident_bytes=300, footprint_bytes=250)
                data = dict(surface=surface, words=size, warm_ms=[1.0]*1000, cold_ms=[5]*30,
                            p95_ms=1, initial_memory=m, memory=[m | dict(after_warm=i) for i in range(0,1001,100)])
                (root/filename).write_text(json.dumps(data))
                entries.append(dict(exportedFileName=filename, suggestedHumanReadableName="Timing-"+surface))
            (root/"manifest.json").write_text(json.dumps([dict(attachments=entries)]))
            self.assertEqual(len(proof.load_timings(root)),2)
            (root/"editor.json").write_text(json.dumps(data | dict(p95_ms=.5)))
            with self.assertRaisesRegex(ValueError,"p95"):
                proof.load_timings(root)
            (root/"editor.json").write_text(json.dumps(data | dict(memory=data["memory"][:-1])))
            with self.assertRaisesRegex(ValueError,"memory"):
                proof.load_timings(root)
