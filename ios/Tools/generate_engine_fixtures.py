# /// script
# requires-python = ">=3.10"
# dependencies = ["fonttools==4.69.1", "uharfbuzz==0.57.0"]
# ///
"""Regenerate EnginePredictions.json from the upstream evaluator via uv run."""

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

import fontTools

ROOT = Path(__file__).resolve().parents[2]
FONT_SHA256 = "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"
VERSIONS = ("4.69.1", "0.57.0", "15.0.0")

sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "scripts"))
import eval_font as evaluator

SAMPLES = (
    "الكتاب",
    "السلام",
    "عليكم",
    "السلام عليكم",
    "لله",
    "الحمد لله",
    "الله",
    "بالله",
    "فلله وحده",
    "لا لأ لإ لآ للا للآ",
    "أ إ آ ؤ ئ ء",
    "سئل مسؤول أكل إجابة آمال",
    "رحمة كتاب من أين بيت جميل بيتا منازل",
    "هذا على هدى الرحمن",
    "لا إله إلا الله",
    "اللهم صل",
    "أفاستكتبناها",
    "ظغثصز",
    "ءابجتثحخدذرزسشصضطظعغفقكلمنهويىآأؤإئة",
)


def internal_only(full):
    # Strip the last base's short marks while retaining its shadda and dagger alif.
    ending = re.compile(r"([^\u064b-\u0652\u0670])([\u064b-\u0652\u0670]*)$")
    return " ".join(
        ending.sub(lambda m: m[1] + "".join(s for s in m[2] if s in "\u0651\u0670"), word)
        for word in full.split(" ")
    )


def generate():
    hb = evaluator.hb
    versions = (fontTools.__version__, hb.__version__, hb.version_string())
    if versions != VERSIONS:
        raise ValueError(f"Expected fonttools, uharfbuzz and HarfBuzz {VERSIONS}, got {versions}")
    path = ROOT / "dist" / "TashkeelKitab.ttf"
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != FONT_SHA256:
        raise ValueError("dist/TashkeelKitab.ttf does not match the pinned font")
    with evaluator.TTFont(path) as ttf:
        names = ttf.getGlyphOrder()
    font = hb.Font(hb.Face(data))
    cases = []
    for raw in SAMPLES:
        if any(char not in evaluator.ARABIC_SET and char != " " for char in raw):
            raise ValueError("The HarfBuzz oracle takes only plain eligible text")
        buffer = hb.Buffer()
        buffer.add_str(raw)
        buffer.guess_segment_properties()
        hb.shape(font, buffer)
        full = evaluator.shape_to_diacritized(font, names, raw)
        cases.append({
            "raw": raw,
            "full": full,
            "internalOnly": internal_only(full),
            "stylisticSet01": evaluator.shape_to_diacritized(font, names, raw, {"ss01": True}),
            # These inputs are all BMP. HarfBuzz character offsets are also UTF-16 offsets.
            "logicalGlyphs": [f"{names[glyph.codepoint]}@{glyph.cluster}" for glyph in reversed(buffer.glyph_infos)],
        })
    seen = {scalar for case in cases for scalar in case["full"]} & evaluator.DIACRITICS
    if seen != evaluator.DIACRITICS:
        raise ValueError(f"Missing generated marks: {evaluator.DIACRITICS - seen}")
    return {
        "fontSHA256": FONT_SHA256,
        "fontTools": versions[0],
        "uharfbuzz": versions[1],
        "harfBuzz": versions[2],
        "cases": cases,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Check that the committed fixture is current")
    args = parser.parse_args()
    output = ROOT / "ios" / "Tests" / "Fixtures" / "EnginePredictions.json"
    fixture = json.dumps(generate(), ensure_ascii=False, indent=2) + "\n"
    if args.check:
        if not output.is_file() or output.read_text(encoding="utf-8") != fixture:
            parser.exit(1, f"Fixture is stale: {output}\n")
    else:
        output.write_text(fixture, encoding="utf-8")


if __name__ == "__main__":
    main()
