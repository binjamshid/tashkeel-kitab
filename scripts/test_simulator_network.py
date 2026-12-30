"""Synthetic macOS process and counter fixtures. No network access is needed."""
import unittest

from observe_simulator_network import counters, processes


class SimulatorNetworkTests(unittest.TestCase):
    def test_runtime_target_and_pid_are_not_interchangeable(self):
        root = "/Users/example/Library/Developer/CoreSimulator/Devices/"
        app = "/data/Containers/Bundle/Application/X/Tashkeel.app/"
        listing = (f"  811 {root}test{app}Tashkeel\n"
                   f"  812 {root}test{app}PlugIns/TashkeelKeyboard.appex/TashkeelKeyboard\n"
                   f"  814 {root}other{app}Tashkeel\n"
                   "  815 /Applications/Tashkeel.app/Tashkeel\n"
                   f"  816 {root}test{app}Other\n")
        self.assertEqual(processes(listing, "test"), {"811": "Tashkeel", "812": "TashkeelKeyboard"})
        self.assertEqual(processes(listing, "missing"), {})
        with self.assertRaisesRegex(ValueError, "duplicate"):
            processes(listing + f"  901 {root}test{app}Tashkeel\n", "test")

    def test_an_empty_listing_without_a_live_positive_control_is_not_evidence(self):
        header = ",bytes_in,bytes_out,\n"
        verified = header + "python3.12.706,8192,8192,\n"
        app = "Tashkeel.812,0,91,\n"
        targets = {"812": "Tashkeel"}
        self.assertEqual(counters(verified + app + verified, "706", targets)[0]["812"], (0, 91))
        for text in ("", header * 2, verified, verified + header, verified.replace(",8192,", ",0,") * 2,
                     verified + app * 2 + verified, verified + "Other.8123,2,4,\n" + verified,
                     verified + "bad\n" + verified, verified.replace("8192", "missing") * 2):
            with self.assertRaises(ValueError):
                counters(text, "706", targets)
