#!/usr/bin/env python3
"""Check a port's SFNT and WOFF2 against the unmodified base font in HarfBuzz."""

import argparse
import json
from io import BytesIO
from pathlib import Path

import uharfbuzz as hb
from context_cases import CASES, SEQUENCE_CASES, SENSE_CASES
from fontTools.ttLib import TTFont, TTLibError
from port_font import FIXTURE_SHA, prepare_face, resource, selection_arguments
from workshop import local_bytes, require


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


def metadata(font, count):
    # Post format 3 and CFF2 may synthesize glyph names. Compare original glyph IDs.
    ids = font.getReverseGlyphMap()
    metrics = {tag: [font[tag][g] for g in font.getGlyphOrder()[:count]]
               for tag in ("hmtx", "vmtx") if tag in font}
    cmap = [{cp: ids[g] for cp, g in table.cmap.items()} for table in font["cmap"].tables]
    classes = {ids[g]: value for g, value in font["GDEF"].table.GlyphClassDef.classDefs.items()
               if ids[g] < count}
    notices = sorted((r.nameID, r.platformID, r.platEncID, r.langID, r.toUnicode())
                     for r in font["name"].names if r.nameID in (0, 7, 8, 9, 11, 12, 13, 14))
    return dict(cmap=cmap, positioning=font.getTableData("GPOS"), metrics=metrics, notices=notices,
                embedding=font["OS/2"].fsType, classes=classes,
                outlines=tuple(t for t in ("glyf", "CFF ", "CFF2") if t in font))


def prediction_examples(*, contextual=False, sequence=False, senses=False):
    fixtures = resource("ios/Tests/Fixtures/EnginePredictions.json", FIXTURE_SHA)
    cases = json.loads(fixtures)["cases"]
    if not cases:
        raise ValueError("No prediction cases were loaded")
    examples = [(case["raw"], case["full"]) for case in cases]
    if contextual or sequence or senses:
        # The v2 iOS engine reads صِلْ (connect). This context calls for
        # the imperative صَلِّ. Keep the original fixture for the v2 port.
        examples = [(raw, "اَللَّٰهُمَّ صَلِّ" if raw == "اللهم صل" else full) for raw, full in examples]
        examples.extend(CASES)
        if sequence or senses:
            examples.extend(SEQUENCE_CASES)
        if senses:
            if not SENSE_CASES:
                raise ValueError("Missing sense cases")
            examples.extend(SENSE_CASES)

    return examples


def verify_outputs(base, paths, family, *, contextual=False, verses=None, sequence=False, senses=False):
    examples = prediction_examples(contextual=contextual, sequence=sequence, senses=senses)
    require(paths, "format")
    count = len(base.getGlyphOrder())
    expected = metadata(base, count)
    base_hb = shaping_font(base)
    untouched = ("Tashkeel 123", "بِتُّ", "بِتُّ، 123", "بَتَّ " * 96)
    results = {}
    for path in paths:
        with TTFont(path, recalcBBoxes=False, recalcTimestamp=False) as output:
            require(output["name"].getBestFamilyName() == family and "fvar" not in output, "family")
            actual = metadata(output, count)
            for key, value in expected.items():
                if value != actual[key]:
                    raise ValueError(f"{path.name}: native {key} differs")
            output_hb = shaping_font(output)
        for number, (raw, full) in enumerate(examples, start=1):
            for language in (None, "ar"):
                expected_shape = shape(base_hb, full, language)
                actual_shape = shape(output_hb, raw, language)
                if not expected_shape or actual_shape != expected_shape:
                    raise ValueError(f"{path.name}: fixture {number} failed for {language or 'default'} language")
        for text in untouched:
            for language in (None, "ar"):
                if shape(output_hb, text, language) != shape(base_hb, text, language):
                    raise ValueError(f"{path.name}: explicit or Latin shaping differs")
        if verses:
            check_verses(output_hb, base_hb, verses)
        results[path.name] = dict(predictions=len(examples) * 2, native=len(untouched) * 2)
    return results


def check_port(base_path, output_ttf, family, *, contextual=False, verses=None, sequence=False, senses=False,
               face=0, axes=None, instance=None, formats=("desktop", "web")):
    base, _ = prepare_face(local_bytes(base_path), face, axes, instance, formats)
    files = [output_ttf] if "desktop" in formats else []
    if "web" in formats:
        files.append(output_ttf.with_suffix(".woff2"))
    with base:
        results = verify_outputs(base, files, family, contextual=contextual, verses=verses, sequence=sequence, senses=senses)
    for name, checks in results.items():
        print(f"{name}: {checks['predictions']} Arabic shaping checks and native layout checks passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-font", type=Path, required=True)
    parser.add_argument("--ttf", "--font", type=Path, required=True, help="desktop TTF/OTF or web-only WOFF2")
    selection_arguments(parser)
    parser.add_argument("--format", choices=("desktop", "web", "both"), default="both")
    parser.add_argument("--family", required=True)
    parser.add_argument("--contextual", action="store_true", help="verify the contextual model and case endings")
    parser.add_argument("--sequence", action="store_true", help="include contextual and multiword regressions")
    parser.add_argument("--senses", action="store_true", help="include sequence, homograph and partial-mark probes")
    parser.add_argument("--verses", type=Path, help="Tanzil Simple Plain with verse numbers")
    args = parser.parse_args()
    try:
        check_port(args.base_font, args.ttf, args.family, contextual=args.contextual, verses=args.verses,
                   sequence=args.sequence, senses=args.senses, face=args.face, axes=dict(args.axis), instance=args.instance,
                   formats=("desktop", "web") if args.format == "both" else (args.format,))
    except (OSError, ValueError, KeyError, TTLibError) as error:
        parser.exit(1, f"Font check failed: {error}\n")
