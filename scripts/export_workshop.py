# /// script
# requires-python = ">=3.12"
# dependencies = ["fonttools[woff]==4.69.1", "uharfbuzz==0.57.0"]
# ///
"""Export the pinned prediction prefix. Run uv run scripts/export_workshop.py [--check].

All integers are big endian. TKP1 contains a Unicode symbol vector (u16 length
and values), a count of transient base glyphs, a vector of ccmp lookup indices,
and a counted lookup list (type, flags, subtable count). Symbol indices beyond
the Unicode vector refer to transient glyphs. Class rules are glyph-independent
OpenType bytes. No outlines, arbitrary instructions or native lookups travel.

With --case-model MODEL, TKP2 replaces the transient count with a u16 mode
(1 = case, 2 = sequence, 3 = sequence with sense rules) and a vector of GDEF classes in transient glyph order.
Only contextual chains may skip both bases and marks (lookup flag 10).
"""

import argparse
import hashlib
import struct
from io import BytesIO
from pathlib import Path

import brotli
from case_lookups import TOKEN_FLAGS, add_contextual_case
from port_font import (
    ARABIC_LETTERS, DIACRITICS, ROOT, SOURCE_SHA, TTFont, check_lookup_refs, load_case_model, prediction_lookups,
)

BASE_SHA = "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c"
PACK = ROOT / "ios/Resources/WorkshopRules.br"
PIN = ROOT / "ios/Shared/FontWorkshopPin.swift"


def words(*values):
    return struct.pack(f">{len(values)}H", *values)


def vector(values):
    return words(len(values), *values)


def class_set(rules, count):
    if not rules:
        return b""
    offsets, body = [], bytearray()
    for rule in rules.ChainSubClassRule:
        offsets.append(2 + 2 * len(rules.ChainSubClassRule) + len(body))
        body.extend(vector(rule.Backtrack))
        body.extend(words(1 + len(rule.Input), *rule.Input))
        body.extend(vector(rule.LookAhead))
        body.extend(records(rule, count, 1 + len(rule.Input)))
    return vector(offsets) + body


def records(rule, count, inputs):
    check_lookup_refs(rule.SubstLookupRecord, count)
    if not inputs or any(not 0 <= rec.SequenceIndex < inputs for rec in rule.SubstLookupRecord):
        raise ValueError("Invalid prediction input index")
    return words(len(rule.SubstLookupRecord), *(n for rec in rule.SubstLookupRecord
                                               for n in (rec.SequenceIndex, rec.LookupListIndex)))


def encode(base, source, model=None):
    lookups, active = prediction_lookups(base, source)
    if model is not None:
        active = add_contextual_case(source, lookups, active, model)
    codes = sorted({32, 160} | set(map(ord, ARABIC_LETTERS)) | set(map(ord, DIACRITICS)))
    symbols = [base.getBestCmap()[code] for code in codes]
    native = set(base.getGlyphOrder())
    extras = [g for g in source.getGlyphOrder() if g not in native and g != "tashkeel.blank"]
    classes = source["GDEF"].table.GlyphClassDef.classDefs
    ids = {name: i for i, name in enumerate(symbols + extras)}
    if len(ids) != len(symbols) + len(extras) or len(native) + len(extras) > 65535:
        raise ValueError("Incompatible prediction symbols")
    if not active or active != sorted(set(active)) or active[0] < 0 or active[-1] != len(lookups) - 1:
        raise ValueError("Invalid prediction lookup order")
    transient = [classes[g] for g in extras]
    if model is None:
        if any(value != 1 for value in transient):
            raise ValueError("Incompatible prediction symbols")
        data = bytearray(b"TKP1" + vector(codes) + words(len(extras)))
    else:
        mode = 3 if model.get("sense_version") == 1 else 2 if "sequence" in model else 1
        if 2 not in transient or not set(transient) <= ({1, 2, 3} if mode in (2, 3) else {1, 2}):
            raise ValueError("Invalid contextual glyph classes")
        data = bytearray(b"TKP2" + vector(codes) + words(mode) + vector(transient))
    data.extend(vector(active) + words(len(lookups)))

    def coverage(cov):
        return vector(sorted(ids[g] for g in cov.glyphs))

    for lookup in lookups:
        if not lookup.SubTable:
            raise ValueError("Empty prediction lookup")
        kind = lookup.SubTable[0].ExtensionLookupType if lookup.LookupType == 7 else lookup.LookupType
        flags = (0, 8, TOKEN_FLAGS) if model is not None and kind == 6 else (0, 8)
        if kind not in (1, 2, 6) or lookup.LookupFlag not in flags:
            raise ValueError("Unexpected lookup or flags")
        data.extend(words(kind, lookup.LookupFlag, len(lookup.SubTable)))
        for sub in lookup.SubTable:
            if lookup.LookupType == 7:
                if sub.ExtensionLookupType != kind:
                    raise ValueError("Unexpected extension")
                sub = sub.ExtSubTable
            if kind in (1, 2):
                data.extend(words(len(sub.mapping)))
                for g, out in sorted(sub.mapping.items()):
                    data.extend(words(ids[g]))
                    data.extend(vector([ids[out]] if kind == 1 else [ids[i] for i in out]))
            elif sub.Format == 2:
                data.extend(words(2) + coverage(sub.Coverage))
                for cd in (sub.BacktrackClassDef, sub.InputClassDef, sub.LookAheadClassDef):
                    data.extend(words(len(cd.classDefs)))
                    for g, value in sorted(cd.classDefs.items()):
                        data.extend(words(ids[g], value))
                data.extend(words(len(sub.ChainSubClassSet)))
                for rules in sub.ChainSubClassSet:
                    block = class_set(rules, len(lookups))
                    data.extend(words(len(block)) + block)
            elif sub.Format == 3:
                data.extend(words(3))
                for group in (sub.BacktrackCoverage, sub.InputCoverage, sub.LookAheadCoverage):
                    data.extend(words(len(group)))
                    for cov in group:
                        data.extend(coverage(cov))
                data.extend(records(sub, len(lookups), len(sub.InputCoverage)))
            else:
                raise ValueError("Unexpected chaining format")
    return bytes(data)


def pinned(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected input digest for {path.name}")
    return TTFont(BytesIO(data))


def generate(case_model=None):
    model = load_case_model(case_model) if case_model is not None else None
    with (pinned(ROOT / "base/Kitab-Regular.woff2", BASE_SHA) as base,
          pinned(ROOT / "dist/TashkeelKitab.ttf", SOURCE_SHA) as source):
        raw = encode(base, source, model)
    if len(raw) > 48 * 1024 * 1024:  # WorkshopFile.maxExpanded
        raise ValueError("Prediction package exceeds the Apple workshop limit")
    packed = brotli.compress(raw, quality=5)
    digest = hashlib.sha256(raw).hexdigest()
    swift = f'''// Generated by scripts/export_workshop.py from the pinned Kitab v2 prediction prefix.
enum FontWorkshopPin {{
    static let length = {len(raw)}
    static let sha256 = "{digest}"
}}
'''
    return packed, swift.encode()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case-model", type=Path, help="model from train_context.py or refine_context.py")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    packed, swift = generate(args.case_model)
    if args.check:
        if PIN.read_bytes() != swift or brotli.decompress(PACK.read_bytes()) != brotli.decompress(packed):
            raise SystemExit("Workshop resource or digest differs")
    else:
        PACK.write_bytes(packed)
        PIN.write_bytes(swift)
    print(f"{PACK.name}: {len(packed):,} bytes")


if __name__ == "__main__":
    main()
