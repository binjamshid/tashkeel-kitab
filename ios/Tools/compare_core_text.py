# /// script
# requires-python = ">=3.10"
# dependencies = ["fonttools==4.69.1", "uharfbuzz==0.57.0"]
# ///
"""Compare the optimized Swift implementation with the upstream HarfBuzz pipeline on macOS."""

import itertools
import random
import subprocess
import tempfile
from pathlib import Path

from generate_engine_fixtures import ROOT, evaluator, generate


def samples():
    alphabet = evaluator.ARABIC_LETTERS
    for length in (1, 2, 3):
        for letters in itertools.product(alphabet, repeat=length):
            yield "".join(letters)
    rng = random.Random(4426)
    for _ in range(1_000):
        yield " ".join(
            "".join(rng.choices(alphabet, k=rng.randrange(1, 13)))
            for _ in range(rng.randrange(1, 6))
        )
    words = "إلى من كتب في البيت اليوم المدرسة العربية الكتاب السلام عليكم لا أحب للغة هذا".split()
    for pair in itertools.product(words, repeat=2):
        yield " ".join(pair)
    yield " ".join(["كتب"] * 1024)
    yield "ا" * 4096
    yield "ت" * 4096
    yield " ".join(["ب"] * 2048)


def main():
    generate()  # Verify font checksum, evaluator versions and mark coverage.
    font_path = ROOT / "dist" / "TashkeelKitab.ttf"
    hb = evaluator.hb
    font = hb.Font(hb.Face(font_path.read_bytes()))
    with evaluator.TTFont(font_path) as face:
        names = face.getGlyphOrder()
    with tempfile.TemporaryDirectory(prefix="tashkeel-parity-") as folder:
        comparison = Path(folder) / "compare"
        source = ROOT / "ios"
        subprocess.run(
            ["xcrun", "swiftc", "-O", "-swift-version", "5", "-Xcc", "-DACCELERATE_NEW_LAPACK",
             *sorted((source / "Shared").glob("*.swift")),
             source / "Tools" / "ComparePredictions.swift", "-o", comparison],
            check=True,
        )
        with tempfile.TemporaryFile(mode="w+", encoding="utf-8") as rows:
            count = 0
            for raw in samples():
                output = evaluator.shape_to_diacritized(font, names, raw)
                print(raw, output, sep="\t", file=rows)
                count += 1
            if count != 49_217:
                raise ValueError(f"Coverage changed unexpectedly to {count} cases")
            rows.seek(0)
            subprocess.run([comparison, font_path], stdin=rows, check=True)


if __name__ == "__main__":
    main()
