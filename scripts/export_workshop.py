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
"""

import argparse
import hashlib
import struct
from io import BytesIO

import brotli
from port_font import (
    ARABIC_LETTERS, DIACRITICS, ROOT, SOURCE_SHA, TTFont, check_lookup_refs, prediction_lookups,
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
        check_lookup_refs(rule.SubstLookupRecord, count)
        offsets.append(2 + 2 * len(rules.ChainSubClassRule) + len(body))
        body.extend(vector(rule.Backtrack))
        body.extend(words(1 + len(rule.Input), *rule.Input))
        body.extend(vector(rule.LookAhead))
        body.extend(records(rule))
    return vector(offsets) + body


def records(rule):
    return words(len(rule.SubstLookupRecord), *(n for rec in rule.SubstLookupRecord
                                               for n in (rec.SequenceIndex, rec.LookupListIndex)))


def encode(base, source):
    lookups, active = prediction_lookups(base, source)
    codes = sorted({32, 160} | set(map(ord, ARABIC_LETTERS)) | set(map(ord, DIACRITICS)))
    symbols = [base.getBestCmap()[code] for code in codes]
    native = set(base.getGlyphOrder())
    extras = [g for g in source.getGlyphOrder() if g not in native and g != "tashkeel.blank"]
    classes = source["GDEF"].table.GlyphClassDef.classDefs
    ids = {name: i for i, name in enumerate(symbols + extras)}
    if len(ids) != len(symbols) + len(extras) or any(classes[g] != 1 for g in extras):
        raise ValueError("Incompatible prediction symbols")
    data = bytearray(b"TKP1" + vector(codes) + words(len(extras)) + vector(active) + words(len(lookups)))

    def coverage(cov):
        return vector(sorted(ids[g] for g in cov.glyphs))

    for lookup in lookups:
        kind = lookup.SubTable[0].ExtensionLookupType if lookup.LookupType == 7 else lookup.LookupType
        if kind not in (1, 2, 6) or lookup.LookupFlag not in (0, 8):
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
                check_lookup_refs(sub.SubstLookupRecord, len(lookups))
                data.extend(words(3))
                for group in (sub.BacktrackCoverage, sub.InputCoverage, sub.LookAheadCoverage):
                    data.extend(words(len(group)))
                    for cov in group:
                        data.extend(coverage(cov))
                data.extend(records(sub))
            else:
                raise ValueError("Unexpected chaining format")
    return bytes(data)


def pinned(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected input digest for {path.name}")
    return TTFont(BytesIO(data))


def generate():
    with (pinned(ROOT / "base/Kitab-Regular.woff2", BASE_SHA) as base,
          pinned(ROOT / "dist/TashkeelKitab.ttf", SOURCE_SHA) as source):
        raw = encode(base, source)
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
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    packed, swift = generate()
    if args.check:
        if PIN.read_bytes() != swift or brotli.decompress(PACK.read_bytes()) != brotli.decompress(packed):
            raise SystemExit("Workshop resource or digest differs")
    else:
        PACK.write_bytes(packed)
        PIN.write_bytes(swift)
    print(f"{PACK.name}: {len(packed):,} bytes")


if __name__ == "__main__":
    main()
