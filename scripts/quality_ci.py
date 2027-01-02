"""Public, focused controls and pinned font comparisons. No private fixture access."""

import argparse
from pathlib import Path
import subprocess
import sys
import unittest
from tempfile import TemporaryDirectory

from quality_data import decode, digest, require

ROOT = Path(__file__).resolve().parents[1]
QA = ROOT / "docs/qa/offline"
PINNED = QA / "pinned.json"


def controls(path, pattern, expected):
    suite = unittest.TestLoader().discover(str(path), pattern=pattern)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    require(result.wasSuccessful() and result.testsRun == expected and not result.skipped
            and not result.expectedFailures, f"expected {expected} passing tests for {pattern}")


def enhanced(ios):
    from swift_language import resources
    with TemporaryDirectory() as scratch:
        binary = Path(scratch) / "measure"
        subprocess.run(["xcrun", "swiftc", "-Xcc", "-DACCELERATE_NEW_LAPACK", "-swift-version", "5", "-whole-module-optimization",
                        *sorted((ios / "Shared").glob("Arabic*.swift")),
                        ios / "Shared/EngineGlyph.swift", ios / "Shared/TashkeelEngine.swift",
                        ios / "Tools/measure_analysis.swift", "-o", binary], check=True)
        witness = Path(scratch) / "witness"
        subprocess.run(["xcrun", "swiftc", "-Xcc", "-DACCELERATE_NEW_LAPACK", "-swift-version", "5", "-O", "-whole-module-optimization",
                        *sorted((ios / "Shared").glob("Arabic*.swift")),
                        ios / "Shared/EngineGlyph.swift", ios / "Shared/TashkeelEngine.swift",
                        ios / "Tools/check_witnesses.swift", "-o", witness], check=True)
        resources(ios, binary.parent)
        proof = binary.parent / "KitabBayan-Regular.ttf"
        subprocess.run([witness, proof if proof.exists() else ROOT / "dist/TashkeelKitab.ttf"],
                       check=True, cwd=ios.parent)
        for mode in ("rules", "hybrid", "keyboard", "typing"):
            outputs = Path(scratch) / f"{mode}.json"
            with outputs.open("wb") as out:
                subprocess.run([binary, ROOT / "dist/TashkeelKitab.ttf", QA / "endings.tsv", mode],
                               cwd=ios.parent, check=True, stdout=out)
            result = subprocess.run([sys.executable, "-B", QA / "endings.py", "--outputs", outputs],
                                    stdout=subprocess.PIPE)
            report = decode(result.stdout.decode())
            require(result.returncode == 0 and report["targets"] == 28 and not report["failed"],
                    f"{mode} ending regression, failed targets {report['failed']}")
            print(f"{mode}: 28/28 targeted decisions")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--swift", action="store_true", help="run the macOS parity check only")
    parser.add_argument("--stage", type=Path, help="Use the matching local stage_apple_workshop build for Swift probes")
    args = parser.parse_args()
    if args.stage and not args.swift:
        parser.error("--stage requires --swift")
    require(digest(PINNED) == "ab8de6501eb51b8c2b824d4cf8730d61c5951d5073f9b8e5e93e37cccdde7504",
            "unreviewed diagnostic baseline")
    baseline = decode(PINNED.read_text(encoding="utf-8"))
    require(digest(ROOT / "dist/TashkeelKitab.ttf") == baseline["artifact_sha256"], "changed pinned font")
    if args.swift:
        command = ["sh", str(QA / "compare_swift.sh")]
    else:
        controls(QA, "test_endings.py", 8)
        controls(ROOT / "scripts", "test_sentence_data.py", 10)
        controls(ROOT / "scripts", "test_sequence.py", 15)
        controls(ROOT / "scripts", "test_quality_*.py", 35)
        controls(ROOT / "scripts", "test_calibrate_editor.py", 3)
        controls(ROOT / "scripts", "test_prior.py", 2)
        controls(ROOT / "scripts", "test_verse_context.py", 1)
        controls(ROOT / "scripts", "test_context_endings.py", 7)
        controls(ROOT / "scripts", "test_scorer.py", 9)
        controls(ROOT / "scripts", "test_measure_news.py", 3)
        controls(ROOT / "scripts", "test_paired_readings.py", 7)
        controls(ROOT / "scripts", "test_select_registers.py", 4)
        controls(ROOT / "scripts", "test_padt.py", 6)
        controls(ROOT / "scripts", "test_structure.py", 5)
        controls(ROOT / "scripts", "test_private_staging.py", 7)
        controls(ROOT / "scripts", "test_neural_compare.py", 10)
        controls(ROOT / "scripts", "test_workshop.py", 16)
        controls(ROOT / "scripts", "test_font_trial.py", 3)
        controls(ROOT / "scripts", "test_pdf.py", 3)
        controls(ROOT / "scripts", "test_offline_host.py", 2)
        controls(ROOT / "scripts", "test_simulator_network.py", 2)
        controls(ROOT / "scripts", "test_case_agreement.py", 5)
        controls(ROOT / "scripts", "test_verse_grammar.py", 5)
        controls(ROOT / "scripts", "export_workshop_test.py", 2)
        subprocess.run([sys.executable, "-B", ROOT / "scripts/witness_check.py",
                        "--verses", ROOT / "ios/Resources/tanzil-plain.txt"], check=True)
        command = [sys.executable, "-B", str(QA / "endings.py")]
    out = subprocess.check_output(command + ["--compare", str(PINNED)], cwd=ROOT)
    report = decode(out.decode("utf-8"))
    require(report["targets"] == 28 and len(report["outputs"]) == 21 and
            report["outputs"] == baseline["outputs"] and report["failed"] == baseline["failed"],
            "changed reference output")
    if args.swift:
        from swift_language import verify
        ios = (args.stage or ROOT).resolve() / "ios"
        verify(ios)
        enhanced(ios)
    print(f"Pinned parity for 21 inputs, 28 targets, {len(report['failed'])} known failures. No release verdict.")


if __name__ == "__main__":
    main()
