#!/usr/bin/env python3
"""Check a port's TTF and WOFF2 against the unmodified base font in HarfBuzz."""

import argparse
import json
from io import BytesIO
from pathlib import Path

import uharfbuzz as hb
from context_cases import CASES, SEQUENCE_CASES
from fontTools.ttLib import TTFont, TTLibError
from port_font import ROOT


def shaping_font(font):
    # HarfBuzz needs an unpacked sfnt when the input is WOFF2.
    font.flavor = None
    data = BytesIO()
    font.save(data)
    return hb.Font(hb.Face(data.getvalue()))


def shape(font, text, language=None):
    buffer = hb.Buffer()
    buffer.add_str(text)
    buffer.guess_segment_properties()
    if language:
        buffer.language = language
    hb.shape(font, buffer)
    return [
        (info.codepoint, pos.x_advance, pos.y_advance, pos.x_offset, pos.y_offset)
        for info, pos in zip(buffer.glyph_infos, buffer.glyph_positions, strict=True)
    ]


def check_verses(output, base, path):
    from train_context import verse_rows

    verses = verse_rows(path)
    failures = []
    for index, words in enumerate(verses, 1):
        plain = " ".join(word for word, _ in words)
        full = " ".join(
            "".join(letter + mark for letter, mark in zip(word, marks, strict=True))
            for word, marks in words
        )
        if shape(output, plain) != shape(base, full):
            failures.append(index)
    if failures:
        raise ValueError(f"Verse shaping differs on {len(failures)} lines, first at {failures[0]}")
    print(f"Verified {len(verses):,} complete verses against the supplied base font")


def check_port(base_path, output_ttf, family, *, contextual=False, verses=None, sequence=False):
    fixtures = ROOT / "ios/Tests/Fixtures/EnginePredictions.json"
    cases = json.loads(fixtures.read_text(encoding="utf-8"))["cases"]
    if not cases:
        raise ValueError("No prediction cases were loaded")
    examples = [(case["raw"], case["full"]) for case in cases]
    if contextual or sequence:
        # The v2 iOS engine reads صِلْ (connect). This context calls for
        # the imperative صَلِّ. Keep the original fixture for the v2 port.
        examples = [(raw, "اَللَّٰهُمَّ صَلِّ" if raw == "اللهم صل" else full) for raw, full in examples]
        examples.extend(CASES)
        if sequence:
            examples.extend(SEQUENCE_CASES)

    with TTFont(base_path, recalcBBoxes=False, recalcTimestamp=False) as base:
        expected_cmap = base.getBestCmap()
        expected_gpos = base.getTableData("GPOS")
        expected_embedding = base["OS/2"].fsType
        base_hb = shaping_font(base)
    for path in (output_ttf, output_ttf.with_suffix(".woff2")):
        with TTFont(path, recalcBBoxes=False, recalcTimestamp=False) as output:
            if (
                output["name"].getBestFamilyName() != family
                or output.getBestCmap() != expected_cmap
                or output.getTableData("GPOS") != expected_gpos
                or output["OS/2"].fsType != expected_embedding
            ):
                raise ValueError(f"{path.name}: family, character map, native positioning or embedding flags differ")
            output_hb = shaping_font(output)
        for number, (raw, full) in enumerate(examples, start=1):
            for language in (None, "ar"):
                expected = shape(base_hb, full, language)
                actual = shape(output_hb, raw, language)
                if actual != expected:
                    raise ValueError(f"{path.name}: fixture {number} failed for {language or 'default'} language")
        if shape(output_hb, "Tashkeel 123") != shape(base_hb, "Tashkeel 123"):
            raise ValueError(f"{path.name}: Latin shaping differs from the base font")
        if verses:
            check_verses(output_hb, base_hb, verses)
        print(f"{path.name}: {len(examples) * 2} Arabic shaping checks and native layout checks passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-font", type=Path, required=True)
    parser.add_argument("--ttf", type=Path, required=True)
    parser.add_argument("--family", required=True)
    parser.add_argument("--contextual", action="store_true", help="verify the contextual model and case endings")
    parser.add_argument("--sequence", action="store_true", help="include contextual and multiword regressions")
    parser.add_argument("--verses", type=Path, help="Tanzil Simple Plain with verse numbers")
    args = parser.parse_args()
    try:
        check_port(args.base_font, args.ttf, args.family, contextual=args.contextual, verses=args.verses,
                   sequence=args.sequence)
    except (OSError, ValueError, KeyError, TTLibError) as error:
        parser.exit(1, f"Font check failed: {error}\n")
