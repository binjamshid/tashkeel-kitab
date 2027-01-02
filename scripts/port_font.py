#!/usr/bin/env python3
"""Apply the bundled Tashkeel Kitab prediction lookups to a licensed local font."""

import argparse
import json
import re
import sys
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory

from build_font import ARABIC_LETTERS, DIACRITICS, add_empty_glyph, shift_gsub_lookups
from case_grammar import GRAMMAR_SHA, SOURCE_SHA
from case_lookups import add_contextual_case
from workshop import (MARKER, WorkshopError, describe_face, local_bytes, open_face, publish,
                      require, select_instance)
from fontTools.misc.psCharStrings import T2CharString
from fontTools.otlLib.builder import buildLookup
from fontTools.ttLib import TTFont, TTLibError
from fontTools.ttLib.tables import otTables as ot
from fontTools.ttLib.tables.otBase import USE_HARFBUZZ_REPACKER

ROOT = Path(getattr(sys, "_MEIPASS", Path(__file__).resolve().parents[1]))
KITAB_SHA = "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c"
FIXTURE_SHA = "99ddae0a505789d126ff264c5759b3b70e96d77c482bb0be512d846938b1f4e2"


def resource(path, expected):
    data = (ROOT / path).read_bytes()
    require(sha256(data).hexdigest() == expected, "integrity")
    return data


def append_empty(font, name, category):
    if "glyf" in font:
        add_empty_glyph(font, name, category)
    else:
        is_cff2 = "CFF2" in font
        cff = font["CFF2" if is_cff2 else "CFF "].cff
        top = cff.topDictIndex[0]
        strings = top.CharStrings
        private = top.FDArray[0].Private if hasattr(top, "FDArray") else top.Private
        program = [] if is_cff2 else [-private.nominalWidthX, "endchar"]
        item = T2CharString(program=program, private=private, globalSubrs=cff.GlobalSubrs)
        if hasattr(top, "FDSelect"):
            top.FDSelect.append(0)
            item.fdSelectIndex = 0
        if strings.charStringsAreIndexed:
            strings.charStrings[name] = len(strings.charStringsIndex)
            strings.charStringsIndex.append(item)
        else:
            strings[name] = item
        font["hmtx"][name] = (0, 0)
        font["GDEF"].table.GlyphClassDef.classDefs[name] = category
    if "vmtx" in font:
        font["vmtx"][name] = (0, 0)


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


def map_prediction_glyphs(kitab, tashkeel, target, *, contextual=False):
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
    if contextual:
        # IGNORE_BASES skips native letters between temporary word tags.
        # Some families omit the unjoined glyph from the base class.
        for char in ARABIC_LETTERS + " ":
            glyph = target_cmap[ord(char)]
            if not target_classes.get(glyph):
                target_classes[glyph] = 1
    for mark in DIACRITICS:
        glyph = target_cmap[ord(mark)]
        if target_classes.setdefault(glyph, 3) != 3:
            raise ValueError(f"Base font does not classify U+{ord(mark):04X} as a mark")

    native = set(kitab.getGlyphOrder())
    order = list(target.getGlyphOrder())
    added = [g for g in tashkeel.getGlyphOrder() if g not in native and g != "tashkeel.blank"]
    require(len(order) + len(added) <= 65535, "glyphs")
    existing = set(order)
    cff = target["CFF "].cff.topDictIndex[0] if "CFF " in target else None
    cid = None
    if cff is not None and hasattr(cff, "ROS"):
        cid = max((int(g[3:]) for g in order if g.startswith("cid")), default=0) + 1
        require(cid + len(added) <= 65536, "glyphs")
        cff.CIDCount = max(cff.CIDCount, cid + len(added))
    for i, glyph in enumerate(added):
        name = f"cid{cid+i:05d}" if cid is not None else f"tashkeel.port.{i}"
        require(name not in existing, "enhanced")
        mapped[glyph] = name
        append_empty(target, name, source_classes[glyph])
        order.append(name)
    if cff is not None:
        cff.charset = order
    target.setGlyphOrder(order)
    target["maxp"].numGlyphs = len(order)
    return mapped


def remap_lookup(lookup, glyphs, target_order, lookup_count):
    def remap_mapping(mapping):
        result = {}
        for glyph, value in mapping.items():
            name = glyphs[glyph]
            # A shared physical space has one native glyph. Its temporary
            # context tags must follow one route back to that same glyph.
            if glyph == "uni00A0" and "space" in mapping and glyphs["space"] == name:
                continue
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
    require(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 -]{0,47}", family) and family == family.strip(), "family")
    require(all(rec.toUnicode().casefold() != family.casefold()
                for rec in names.names if rec.nameID in (1, 16, 21)), "family")
    token = re.sub("[^a-zA-Z0-9-]", "", style)
    if not token or len(token) > 14:
        token = "Style" + sha256(style.encode()).hexdigest()[:8]
    postscript_name = f"{family.replace(' ', '')}-{token}"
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
    names.removeNames(nameID=25)
    names.addName(MARKER, platforms=((3, 1, 0x0409),), minNameID=255)
    if "CFF " in font:
        cff = font["CFF "].cff
        cff.fontNames = [postscript_name]
        top = cff.topDictIndex[0]
        top.FamilyName = family
        top.FullName = f"{family} {token}"
        if hasattr(top, "FDArray"):
            for i, fd in enumerate(top.FDArray):
                fd.FontName = f"{postscript_name[:55]}-{i}"
    return postscript_name


def load_case_model(path):
    return decode_case_model(local_bytes(path))


def decode_case_model(data):
    model = json.loads(data)
    if (not isinstance(model, dict) or model.get("source") != SOURCE_SHA
            or model.get("grammar") != GRAMMAR_SHA
            or not isinstance(model.get("governors"), dict)
            or not isinstance(model.get("changes"), list)
            or not isinstance(model.get("guards"), list)
            or not model["changes"] or not model["guards"]):
        raise ValueError("Invalid or outdated case model. Regenerate it with train_context.py")
    if sha256((ROOT / "dist/TashkeelKitab.ttf").read_bytes()).hexdigest() != SOURCE_SHA:
        raise ValueError("The trained model requires the original Tashkeel Kitab v2 font")
    if "sense_version" in model and ("sequence" not in model or type(model["sense_version"]) is not int
                                     or model["sense_version"] != 1):
        raise ValueError("Invalid sense overlay. Regenerate with sense_rules.py")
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


def prepare_face(data, face, axes, instance, formats):
    target = open_face(data, face)
    report = describe_face(target)
    if report["issues"]:
        raise WorkshopError(report["issues"][0], ", ".join(report["missing"]))
    if "web" in formats:
        require(not report["fsType"] & 12, "embedding")
    # Retain raw GPOS on static fonts after capability inspection.
    target.tables.pop("GPOS", None)
    coordinates = select_instance(target, axes, instance)
    if coordinates:
        # Freeze metrics and layout before adding glyphs. This also keeps GPOS
        # independent of the optional sequence compiler's GSUB repacker choice.
        with target:
            target.flavor = target.flavorData = None
            stream = BytesIO()
            target.save(stream)
        target = TTFont(stream, recalcBBoxes=False, recalcTimestamp=False)
    return target, coordinates


def compile_face(target, family, model):
    with (TTFont(BytesIO(resource("base/Kitab-Regular.woff2", KITAB_SHA))) as kitab,
          TTFont(BytesIO(resource("dist/TashkeelKitab.ttf", SOURCE_SHA))) as tashkeel):
        gsub = target["GSUB"].table
        if getattr(gsub, "FeatureVariations", None) is not None:
            raise ValueError("Base font uses unsupported GSUB feature variations")
        if target["GDEF"].table.GlyphClassDef is None:
            raise ValueError("Base font needs a GDEF glyph class definition")

        lookups, predictions = prediction_lookups(kitab, tashkeel)
        if model is not None:
            predictions = add_contextual_case(tashkeel, lookups, predictions, model)
        glyphs = map_prediction_glyphs(kitab, tashkeel, target, contextual=model is not None)
        target_order = target.getReverseGlyphMap()
        for lookup in lookups:
            remap_lookup(lookup, glyphs, target_order, len(lookups))
        shift_gsub_lookups(gsub, len(lookups))
        require(len(lookups) + len(gsub.LookupList.Lookup) <= 65535, "glyphs")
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

        target.flavor = None
        target.flavorData = None
        return output_name


def port_font(base_path, family, output_dir, case_model=None, *, face=0, axes=None, instance=None,
              formats=("desktop", "web"), source_sha=None, model_sha=None):
    """Calling the CLI/API affirms modification and export rights for the chosen formats."""
    from check_font_port import verify_outputs

    require(formats and set(formats) <= {"desktop", "web"}, "format")
    source = local_bytes(base_path)
    digest = sha256(source).hexdigest()
    require(source_sha is None or source_sha == digest, "changed")
    model = digest_model = None
    if case_model is not None:
        raw = local_bytes(case_model)
        digest_model = sha256(raw).hexdigest()
        require(model_sha is None or digest_model == model_sha, "integrity")
        model = decode_case_model(raw)
    elif model_sha:
        raise WorkshopError("integrity")
    target, coordinates = prepare_face(source, face, axes, instance, formats)
    output_dir = Path(output_dir)
    output_dir.mkdir(parents=True, exist_ok=True)
    with target, TemporaryDirectory(prefix=".workshop-", dir=output_dir) as temp:
        name = compile_face(target, family, model)
        desktop = Path(temp) / (name + (".ttf" if "glyf" in target else ".otf"))
        target.save(desktop)
        files = [desktop] if "desktop" in formats else []
        if "web" in formats:
            web = desktop.with_suffix(".woff2")
            with TTFont(desktop, recalcBBoxes=False, recalcTimestamp=False) as web_font:
                web_font.flavor = "woff2"
                web_font.save(web)
            files.append(web)
        base, _ = prepare_face(source, face, axes, instance, formats)
        with base:
            checks = verify_outputs(base, files, family, contextual=bool(model),
                                    sequence=bool(model and model.get("sequence")),
                                    senses=bool(model and model.get("sense_version")))
        manifest = dict(schema=1, outcome="verified", face=face, family=family, axes=coordinates,
                        source_sha256=digest, prediction_sha256=SOURCE_SHA,
                        case_sha256=digest_model, checks=checks,
                        outputs={path.name: sha256(path.read_bytes()).hexdigest() for path in files})
        report = desktop.with_suffix(".json")
        report.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        require(sha256(local_bytes(base_path)).hexdigest() == digest, "changed")
        return publish([*files, report], output_dir)


def parse_axis(arg):
    tag, sep, value = arg.partition("=")
    if not sep or len(tag) != 4:
        raise argparse.ArgumentTypeError("expected TAG=NUMBER")
    return tag, float(value)


def selection_arguments(parser):
    parser.add_argument("--face", type=int, default=0, help="zero-based face in a collection")
    parser.add_argument("--instance", type=int, help="zero-based named variable instance")
    parser.add_argument("--axis", action="append", type=parse_axis, default=[], help="e.g. wght=700")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-font", type=Path, required=True, help="local font licensed for modification")
    parser.add_argument("--family", required=True, help="family name for the generated font")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "data/font-port/output")
    parser.add_argument("--case-model", type=Path, help="model from train_context.py or refine_context.py")
    selection_arguments(parser)
    parser.add_argument("--format", choices=("desktop", "web", "both"), default="both",
                        help="running this command confirms rights to modify and export these formats")
    args = parser.parse_args()
    try:
        formats = ("desktop", "web") if args.format == "both" else (args.format,)
        files = port_font(args.base_font, args.family, args.output_dir, args.case_model, face=args.face,
                          instance=args.instance, axes=dict(args.axis), formats=formats)
        for path in files[:-1]:
            print(path)
    except ImportError as error:
        parser.exit(1, f"Install the verifier dependencies from desktop/requirements.txt ({error})\n")
    except (OSError, ValueError, KeyError, TTLibError) as error:
        parser.exit(1, f"Font port failed: {error}\n")


if __name__ == "__main__":
    main()
