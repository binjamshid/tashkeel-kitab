#!/usr/bin/env python3
"""Check a port's TTF and WOFF2 against the unmodified base font in HarfBuzz."""

import argparse
import json
from io import BytesIO
from pathlib import Path

import uharfbuzz as hb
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


def check_port(base_path, output_ttf, family):
    fixtures = ROOT / "ios/Tests/Fixtures/EnginePredictions.json"
    cases = json.loads(fixtures.read_text(encoding="utf-8"))["cases"]
    if not cases:
        raise ValueError("No prediction cases were loaded")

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
        for number, case in enumerate(cases, start=1):
            for language in (None, "ar"):
                expected = shape(base_hb, case["full"], language)
                actual = shape(output_hb, case["raw"], language)
                if actual != expected:
                    raise ValueError(f"{path.name}: fixture {number} failed for {language or 'default'} language")
        if shape(output_hb, "Tashkeel 123") != shape(base_hb, "Tashkeel 123"):
            raise ValueError(f"{path.name}: Latin shaping differs from the base font")
        print(f"{path.name}: {len(cases) * 2} Arabic shaping checks and native layout checks passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-font", type=Path, required=True)
    parser.add_argument("--ttf", type=Path, required=True)
    parser.add_argument("--family", required=True)
    args = parser.parse_args()
    try:
        check_port(args.base_font, args.ttf, args.family)
    except (OSError, ValueError, KeyError, TTLibError) as error:
        parser.exit(1, f"Font check failed: {error}\n")
