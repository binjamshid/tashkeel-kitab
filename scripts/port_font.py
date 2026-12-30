#!/usr/bin/env python3
"""Apply the bundled Tashkeel Kitab prediction lookups to a licensed TrueType font."""

import argparse
import json
import re
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory

from build_font import ARABIC_LETTERS, DIACRITICS, add_empty_glyph, shift_gsub_lookups
from case_grammar import GRAMMAR_SHA, SOURCE_SHA
from case_lookups import add_contextual_case
from fontTools.otlLib.builder import buildLookup
from fontTools.ttLib import TTFont, TTLibError
from fontTools.ttLib.tables import otTables as ot
from fontTools.ttLib.tables.otBase import USE_HARFBUZZ_REPACKER

ROOT = Path(__file__).resolve().parents[1]
NO_REQUIRED_FEATURE = 0xFFFF


def prediction_lookups(kitab, tashkeel):
    """Identify the shared ccmp prefix before any of the original Kitab lookups."""
    original = kitab["GSUB"].table
    compiled = tashkeel["GSUB"].table
    original_features = original.FeatureList.FeatureRecord
    compiled_features = compiled.FeatureList.FeatureRecord[:len(original_features)]
    predictions = None
    offset = None
    for before, after in zip(original_features, compiled_features, strict=True):
        if before.FeatureTag != after.FeatureTag:
            raise ValueError("The bundled fonts have different native GSUB features")
        if before.FeatureTag != "ccmp":
            continue
        native = before.Feature.LookupListIndex
        combined = after.Feature.LookupListIndex
        if not native or len(combined) <= len(native):
            raise ValueError("The bundled font has no ccmp prediction prefix")
        prefix, suffix = combined[:-len(native)], combined[-len(native):]
        shift = suffix[0] - native[0]
        if predictions is not None and (prefix != predictions or shift != offset):
            raise ValueError("The bundled Arabic composition features disagree")
        predictions, offset = prefix, shift
    if not predictions or not all(0 <= index < offset for index in predictions):
        raise ValueError("Could not locate the bundled prediction lookups")
    for before, after in zip(original_features, compiled_features, strict=True):
        expected = [index + offset for index in before.Feature.LookupListIndex]
        if before.FeatureTag == "ccmp":
            expected = predictions + expected
        if after.Feature.LookupListIndex != expected:
            raise ValueError(f"Unexpected bundled {before.FeatureTag} lookup order")
    return compiled.LookupList.Lookup[:offset], predictions


def map_prediction_glyphs(kitab, tashkeel, target):
    source_cmap = kitab.getBestCmap()
    target_cmap = target.getBestCmap()
    required = {0x20} | set(map(ord, ARABIC_LETTERS)) | set(map(ord, DIACRITICS))
    missing = required - target_cmap.keys()
    if missing:
        labels = ", ".join(f"U+{codepoint:04X}" for codepoint in sorted(missing))
        raise ValueError(f"Base font is missing required characters: {labels}")
    mapped = {source_cmap[cp]: target_cmap[cp] for cp in required}
    mapped[source_cmap[0xA0]] = target_cmap.get(0xA0, target_cmap[0x20])

    source_classes = tashkeel["GDEF"].table.GlyphClassDef.classDefs
    target_classes = target["GDEF"].table.GlyphClassDef.classDefs
    for mark in DIACRITICS:
        glyph = target_cmap[ord(mark)]
        if target_classes.setdefault(glyph, 3) != 3:
            raise ValueError(f"Base font does not classify U+{ord(mark):04X} as a mark")

    native = set(kitab.getGlyphOrder())
    order = list(target.getGlyphOrder())
    for glyph in tashkeel.getGlyphOrder():
        if glyph in native or glyph == "tashkeel.blank":
            continue
        name = f"tashkeel.port.{glyph}"
        if name in target["glyf"].glyphs:
            raise ValueError(f"Base font already has prediction glyph {name}")
        mapped[glyph] = name
        add_empty_glyph(target, name, source_classes[glyph])
        order.append(name)
    target.setGlyphOrder(order)
    return mapped


def remap_lookup(lookup, glyphs, target_order, lookup_count):
    def remap_mapping(mapping):
        result = {}
        for glyph, value in mapping.items():
            name = glyphs[glyph]
            if result.setdefault(name, value) != value:
                raise ValueError(f"Base glyph {name} maps to incompatible prediction rules")
        return result

    for subtable in lookup.SubTable:
        lookup_type = lookup.LookupType
        if lookup_type == 7:
            lookup_type, subtable = subtable.ExtensionLookupType, subtable.ExtSubTable
        if lookup_type == 1:
            subtable.mapping = remap_mapping({glyph: glyphs[out] for glyph, out in subtable.mapping.items()})
        elif lookup_type == 2:
            subtable.mapping = remap_mapping({
                glyph: [glyphs[out] for out in outputs] for glyph, outputs in subtable.mapping.items()
            })
        elif lookup_type == 6 and subtable.Format == 2:
            for classes in (subtable.BacktrackClassDef, subtable.InputClassDef, subtable.LookAheadClassDef):
                classes.classDefs = remap_mapping(classes.classDefs)
            subtable.Coverage.glyphs = sorted({glyphs[g] for g in subtable.Coverage.glyphs}, key=target_order.__getitem__)
            for rules in subtable.ChainSubClassSet:
                if rules:
                    for rule in rules.ChainSubClassRule:
                        check_lookup_refs(rule.SubstLookupRecord, lookup_count)
        elif lookup_type == 6 and subtable.Format == 3:
            for coverage in subtable.BacktrackCoverage + subtable.InputCoverage + subtable.LookAheadCoverage:
                coverage.glyphs = sorted({glyphs[g] for g in coverage.glyphs}, key=target_order.__getitem__)
            check_lookup_refs(subtable.SubstLookupRecord, lookup_count)
        else:
            raise ValueError(f"Unsupported bundled prediction lookup type {lookup_type}")


def check_lookup_refs(records, lookup_count):
    if any(record.LookupListIndex >= lookup_count for record in records):
        raise ValueError("A prediction rule depends on a native Kitab lookup")


def add_arabic_ccmp(gsub, predictions):
    """Prepend predictions to Arabic ccmp while preserving other scripts and native features."""
    scripts = gsub.ScriptList.ScriptRecord
    arabic = next((entry.Script for entry in scripts if entry.ScriptTag == "arab"), None)
    if arabic is None or arabic.DefaultLangSys is None:
        raise ValueError("Base font needs a default Arabic GSUB language system")

    features = gsub.FeatureList.FeatureRecord
    replacements = {}
    for lang in [arabic.DefaultLangSys, *(entry.LangSys for entry in arabic.LangSysRecord)]:
        active = [lang.ReqFeatureIndex, *lang.FeatureIndex]
        native = next((index for index in active
                       if index != NO_REQUIRED_FEATURE and features[index].FeatureTag == "ccmp"), None)
        if native not in replacements:
            record = ot.FeatureRecord()
            record.FeatureTag = "ccmp"
            record.Feature = ot.Feature()
            record.Feature.FeatureParams = None
            native_lookups = features[native].Feature.LookupListIndex if native is not None else []
            record.Feature.LookupListIndex = predictions + native_lookups
            record.Feature.LookupCount = len(record.Feature.LookupListIndex)
            replacements[native] = len(features)
            features.append(record)
        index = replacements[native]
        if native is None:
            lang.FeatureIndex.append(index)
        elif lang.ReqFeatureIndex == native:
            lang.ReqFeatureIndex = index
        else:
            lang.FeatureIndex = [index if old == native else old for old in lang.FeatureIndex]
        lang.FeatureCount = len(lang.FeatureIndex)

    order = sorted(range(len(features)), key=lambda index: features[index].FeatureTag)
    indexes = {index: position for position, index in enumerate(order)}
    for entry in scripts:
        for lang in [entry.Script.DefaultLangSys, *(item.LangSys for item in entry.Script.LangSysRecord)]:
            if lang is None:
                continue
            lang.FeatureIndex = sorted(indexes[index] for index in lang.FeatureIndex)
            if lang.ReqFeatureIndex != NO_REQUIRED_FEATURE:
                lang.ReqFeatureIndex = indexes[lang.ReqFeatureIndex]
    gsub.FeatureList.FeatureRecord = [features[index] for index in order]
    gsub.FeatureList.FeatureCount = len(features)


def rename_font(font, family):
    names = font["name"]
    style = names.getBestSubFamilyName() or "Regular"
    postscript_name = f"{family.replace(' ', '')}-{style.replace(' ', '')}"
    if not re.fullmatch(r"[A-Za-z0-9-]{1,63}", postscript_name):
        raise ValueError("Family and style must form an ASCII PostScript name of up to 63 characters")
    full_name = f"{family} {style}"
    names.removeNames(nameID=18)
    names.removeNames(nameID=20)
    replacements = {
        1: family, 2: style, 3: postscript_name, 4: full_name, 6: postscript_name,
        16: family, 17: style, 21: family, 22: style,
    }
    for name_id, value in replacements.items():
        names.removeNames(nameID=name_id)
        names.setName(value, name_id, 3, 1, 0x0409)
    return postscript_name


def load_case_model(path):
    model = json.loads(path.read_text(encoding="utf-8"))
    if (not isinstance(model, dict) or model.get("source") != SOURCE_SHA
            or model.get("grammar") != GRAMMAR_SHA
            or not isinstance(model.get("governors"), dict)
            or not isinstance(model.get("changes"), list)
            or not isinstance(model.get("guards"), list)
            or not model["changes"] or not model["guards"]):
        raise ValueError("Invalid or outdated case model. Regenerate it with train_context.py")
    if sha256((ROOT / "dist/TashkeelKitab.ttf").read_bytes()).hexdigest() != SOURCE_SHA:
        raise ValueError("The trained model requires the original Tashkeel Kitab v2 font")
    if "sequence" in model:
        from sequence_grammar import SEQUENCE_SHA

        sequence = model["sequence"]
        if not isinstance(sequence, dict) or sequence.get("grammar") != SEQUENCE_SHA:
            raise ValueError("Sequence grammar changed. Regenerate with refine_context.py")
        if (not isinstance(sequence.get("labels"), dict) or not sequence["labels"]
                or not isinstance(sequence.get("pronouns"), dict)
                or not all(isinstance(sequence.get(key), list)
                           for key in ("coarse", "roles", "readings", "phrases"))
                or not sequence["coarse"] or sequence["coarse"][0] != 0
                or not any(sequence[key] for key in ("roles", "readings", "phrases"))
                or any(not isinstance(label, int) or not 0 < label < len(sequence["coarse"])
                       for label in sequence["labels"].values())):
            raise ValueError("Incomplete sequence model. Regenerate with refine_context.py")
    return model


def port_font(base_path, family, output_dir, case_model=None):
    model = load_case_model(case_model) if case_model is not None else None
    with (TTFont(ROOT / "base/Kitab-Regular.woff2") as kitab,
          TTFont(ROOT / "dist/TashkeelKitab.ttf") as tashkeel,
          TTFont(base_path) as target):
        required = {"glyf", "hmtx", "cmap", "name", "GDEF", "GPOS", "GSUB"}
        if not required.issubset(target.keys()) or "fvar" in target or target.getBestCmap() is None:
            raise ValueError("Base font needs static TrueType outlines and Arabic OpenType layout tables")
        gsub = target["GSUB"].table
        if getattr(gsub, "FeatureVariations", None) is not None:
            raise ValueError("Base font uses unsupported GSUB feature variations")
        if target["GDEF"].table.GlyphClassDef is None:
            raise ValueError("Base font needs a GDEF glyph class definition")

        lookups, predictions = prediction_lookups(kitab, tashkeel)
        if model is not None:
            predictions = add_contextual_case(tashkeel, lookups, predictions, model)
        glyphs = map_prediction_glyphs(kitab, tashkeel, target)
        target_order = target.getReverseGlyphMap()
        for lookup in lookups:
            remap_lookup(lookup, glyphs, target_order, len(lookups))
        shift_gsub_lookups(gsub, len(lookups))
        gsub.LookupList.Lookup = lookups + gsub.LookupList.Lookup
        gsub.LookupList.LookupCount = len(gsub.LookupList.Lookup)
        add_arabic_ccmp(gsub, predictions)
        if model and model.get("sequence"):
            # Keep the lookup headers within the 16-bit LookupList range.
            # Both native and trained subtables need 32-bit offsets here.
            # The HarfBuzz repacker can overflow on this many shared tables.
            target.cfg[USE_HARFBUZZ_REPACKER] = False
            for i, lookup in enumerate(gsub.LookupList.Lookup):
                if lookup.LookupType != 7:
                    gsub.LookupList.Lookup[i] = buildLookup(
                        lookup.SubTable,
                        flags=lookup.LookupFlag,
                        markFilterSet=getattr(lookup, "MarkFilteringSet", None),
                        table="GSUB",
                        extension=True,
                    )
        output_name = rename_font(target, family)
        if "DSIG" in target:
            del target["DSIG"]

        ttf = output_dir / f"{output_name}.ttf"
        woff2 = ttf.with_suffix(".woff2")
        inputs = {base_path.resolve(), (ROOT / "dist/TashkeelKitab.ttf").resolve(),
                  (ROOT / "dist/TashkeelKitab.woff2").resolve(), (ROOT / "base/Kitab-Regular.woff2").resolve()}
        if inputs.intersection((ttf.resolve(), woff2.resolve())):
            raise ValueError("Output would overwrite an input font")
        output_dir.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=output_dir) as temp:
            pending_ttf = Path(temp) / ttf.name
            pending_woff2 = pending_ttf.with_suffix(".woff2")
            target.flavor = None
            target.save(pending_ttf)
            with TTFont(pending_ttf, recalcBBoxes=False, recalcTimestamp=False) as web_font:
                web_font.flavor = "woff2"
                web_font.save(pending_woff2)
            pending_ttf.replace(ttf)
            pending_woff2.replace(woff2)
        print(ttf)
        print(woff2)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-font", type=Path, required=True, help="local font licensed for modification")
    parser.add_argument("--family", required=True, help="family name for the generated font")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "data/font-port/output")
    parser.add_argument("--case-model", type=Path, help="model from train_context.py or refine_context.py")
    args = parser.parse_args()
    try:
        port_font(args.base_font, args.family, args.output_dir, args.case_model)
    except (OSError, ValueError, KeyError, TTLibError) as error:
        parser.exit(1, f"Font port failed: {error}\n")


if __name__ == "__main__":
    main()
