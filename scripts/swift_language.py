"""Run the focused language XCTest suites from a standalone macOS test host."""
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
SUITES = ("EngineTests", "ArabicGrammarTests", "InflectionTests", "SenseTests", "NumberGrammarTests",
          "ConstructionTests", "ProsodyTests", "JudgmentTests", "SentenceTests", "SyntaxTests", "AnalysisTests", "WitnessTests",
          "FontWorkshopTests", "InputSessionTests")


def resources(ios, folder):
    # Exercise the app's actual Bundle.main fallback on the standalone host.
    shutil.copyfile(ios.parent / "dist/TashkeelKitab.ttf", folder / "TashkeelKitab.ttf")
    for name in ("ArabicScorer.bin", "Witnesses.json", "tanzil-plain.txt", "ArabicScorer-policy.json",
                 "OFL.txt", "LICENSE.txt", "VerseGrammar.json", "MASAQ-LICENSE.txt"):
        shutil.copyfile(ios / "Resources" / name, folder / name)
    for name in ("KitabBayan-Regular.ttf", "ArabicSentence.bin", "ArabicSelection.json",
                 "ArabicSyntax.bin", "ArabicKeys.bin"):
        path = ios / "Resources" / name
        if path.is_file():
            shutil.copyfile(path, folder / name)


def verify(ios=ROOT / "ios"):
    developer = Path(subprocess.check_output(["xcode-select", "-p"], text=True).strip())
    platform = developer / "Platforms/MacOSX.platform/Developer"
    framework, library = platform / "Library/Frameworks", platform / "usr/lib"
    # Xcode 16.4's libXCTestSwiftSupport loads XCTestCore via @rpath.
    # Newer Xcodes add this path to the support library themselves.
    private_frameworks = platform / "Library/PrivateFrameworks"
    shared = ios / "Shared"
    with TemporaryDirectory() as tmp:
        folder = Path(tmp)
        resources(ios, folder)
        binary = folder / "language"
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-Xcc", "-DACCELERATE_NEW_LAPACK",
                        "-whole-module-optimization", "-F", framework, "-I", library, "-L", library,
                        "-Xlinker", "-rpath", "-Xlinker", framework,
                        "-Xlinker", "-rpath", "-Xlinker", private_frameworks,
                        "-Xlinker", "-rpath", "-Xlinker", library,
                        *sorted(shared.glob("Arabic*.swift")), *sorted(shared.glob("FontWorkshop*.swift")),
                        *sorted((ios / "Keyboard/Input").glob("*.swift")),
                        shared / "EngineGlyph.swift",
                        shared / "TashkeelEngine.swift", *(ios / f"Tests/{suite}.swift" for suite in SUITES),
                        ios / "Tools/check_language.swift", "-o", binary], cwd=ROOT, check=True)
        subprocess.run([binary], cwd=ROOT, check=True)


if __name__ == "__main__":
    verify()
