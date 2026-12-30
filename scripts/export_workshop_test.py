"""Focused pack checks. Run alongside export_workshop.py with its pinned dependencies."""
import hashlib
import json
import struct
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import brotli
from fontTools.ttLib import TTFont

from build_font import (ARABIC_LETTERS, IGNORE_MARKS, make_chain_fmt2_subtable,
                        make_single_lookup, wrap_extension_lookup)
from case_grammar import GRAMMAR_SHA, SOURCE_SHA
from export_workshop import BASE_SHA, PACK, PIN, ROOT, encode, pinned
from port_font import load_case_model
from sequence_grammar import SEQUENCE_SHA


class WorkshopTest(unittest.TestCase):
    def test_pin_and_mutation(self):
        packed = PACK.read_bytes()
        data = brotli.decompress(packed)
        pin = PIN.read_text()
        self.assertIn(str(len(data)), pin)
        self.assertIn(hashlib.sha256(data).hexdigest(), pin)
        self.assertNotIn(hashlib.sha256(data[:-1]).hexdigest(), pin)
        with self.assertRaisesRegex(ValueError, "digest"):
            pinned(PACK, BASE_SHA)
        if data[:4] == b"TKP1":
            self.assertEqual(hashlib.sha256(packed).hexdigest(),
                             "e568880c9a44429abcfac6aa5d5aaa7fb059ad1394f527910cdf16ac64ba3968")
            self.assertEqual(len(data), 10615830)
            self.assertEqual(hashlib.sha256(data).hexdigest(),
                             "3ffcc69f6d22c864df770944de62fb8504c49afb941f13b21486a8d3f0268bae")

        # Exercise the real grammar with a tiny stand-in for the original 55
        # lookups. Never write a package or replace the approved resource.
        model = dict(source=SOURCE_SHA, grammar=GRAMMAR_SHA, governors={},
                     guards=[["كتب", "", "", [[0, "َ"]]]], changes=[["كتب", "", "", [[1, "َ"]]]])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "model.json"
            for mode in (1, 2, 3):
                if mode == 3:
                    model["sense_version"] = 1
                if mode in (2, 3):
                    # Fill all terminal groups to exercise the 16-bit offsets
                    # of dense sequence tables with shared context classes.
                    pairs = [a + b for a in ARABIC_LETTERS for b in ARABIC_LETTERS][:80]
                    model["sequence"] = dict(
                        grammar=SEQUENCE_SHA, pronouns={"كتابه": "ُ"},
                        labels={p + c: i + 1 for i, p in enumerate(pairs) for c in ARABIC_LETTERS},
                        coarse=[0] + [i % 32 + 1 for i in range(80)],
                        roles=[[[i], j, [], "ُ"] for i in range(1, 81) for j in range(1, 81)],
                        readings=[["كتب", 1, 2, [[2, "ُ"]]]], phrases=[])
                path.write_text(json.dumps(model))
                prefix = [make_single_lookup({"space": "uni00A0"})] * 55
                with (self.subTest(mode=mode),
                      pinned(ROOT / "base/Kitab-Regular.woff2", BASE_SHA) as base,
                      pinned(ROOT / "dist/TashkeelKitab.ttf", SOURCE_SHA) as source,
                      patch("export_workshop.prediction_lookups", return_value=(prefix, list(range(33, 55))))):
                    if mode in (2, 3):
                        # Exercise all 16 dispatch buckets and include their
                        # nested lookup headers in the offset bound below.
                        glyphs = [source.getBestCmap()[ord(c)] for c in ARABIC_LETTERS]
                        classes = {g: i + 1 for i, g in enumerate(glyphs)}
                        for i in range(45, 51):
                            rules = [([] if i == 49 else [c], [], [c] if i == 49 else [], [(0, 0)])
                                     for c in classes.values()]
                            sub = make_chain_fmt2_subtable(source.getReverseGlyphMap(), classes, classes,
                                                           classes, {1: rules}, glyphs[:1])
                            prefix[i] = wrap_extension_lookup([sub], IGNORE_MARKS)
                    raw = encode(base, source, load_case_model(path))
                    self.assertEqual(raw[:4], b"TKP2")
                    self.check_rules(raw, synthetic_mode=mode)

    def test_read_every_rule_against_kitab_symbols(self):
        self.check_rules(brotli.decompress(PACK.read_bytes()))

    def check_rules(self, raw, synthetic_mode=None):
        self.assertIn(raw[:4], (b"TKP1", b"TKP2"))
        pos = 4

        def u16():
            nonlocal pos
            value = struct.unpack_from(">H", raw, pos)[0]
            pos += 2
            return value

        def vector():
            return [u16() for _ in range(u16())]

        with TTFont(ROOT / "base/Kitab-Regular.woff2") as font:
            cmap = font.getBestCmap()
            glyphs = [font.getGlyphID(cmap[cp]) for cp in vector()]
            n = len(font.getGlyphOrder())
            native = [(len(lookup.SubTable), lookup.LookupFlag) for lookup in font["GSUB"].table.LookupList.Lookup]
        contextual = raw[:4] == b"TKP2"
        if contextual:
            mode = u16()
            self.assertIn(mode, (1, 2, 3))
            gdef = vector()
            extra = len(gdef)
            self.assertGreater(extra, 761)
            self.assertEqual(gdef[:761], [1] * 761)
            self.assertIn(2, gdef)
            self.assertLessEqual(set(gdef[761:]), {2, 3} if mode in (2, 3) else {2})
            if synthetic_mode:
                self.assertEqual(mode, synthetic_mode)
                self.assertEqual(gdef.count(3), 2 if mode in (2, 3) else 0)
        else:
            extra = u16()
            self.assertEqual(extra, 761)
        self.assertLessEqual(n + extra, 65535)
        glyphs += list(range(n, n + extra))
        active = vector()
        count = u16()
        if contextual:
            self.assertGreater(count, 55)
            self.assertGreater(len(active), 22)
            self.assertEqual(active[:6], list(range(33, 39)))
            self.assertEqual(active, sorted(set(active)))
            self.assertEqual(active[-1], count - 1)
        else:
            self.assertEqual(active, list(range(33, 55)))
            self.assertEqual(count, 55)
        chains = 0
        largest = 0
        token_lookups = set()
        headers = []
        for index in range(count):
            kind, flags, parts = u16(), u16(), u16()
            headers.append((parts, flags))
            self.assertGreater(parts, 0)
            if contextual and flags == 10:
                self.assertEqual(kind, 6)
                token_lookups.add(index)
            else:
                self.assertIn(flags, (0, 8))
            for _ in range(parts):
                if kind in (1, 2):
                    mapping = {}
                    for _ in range(u16()):
                        key = glyphs[u16()]
                        values = [glyphs[v] for v in vector()]
                        self.assertEqual(mapping.setdefault(key, values), values)
                        if kind == 1:
                            self.assertEqual(len(values), 1)
                    coverage = 6 + 2 * len(mapping)
                    if kind == 2:
                        coverage += sum(2 + 2 * len(values) for values in mapping.values())
                    self.assertLess(coverage, 65536)
                    continue
                self.assertEqual(kind, 6)
                fmt = u16()
                if fmt == 3:
                    for group in range(3):
                        length = u16()
                        if group == 1:
                            inputs = length
                            self.assertGreater(inputs, 0)
                        for _ in range(length):
                            self.assertTrue({glyphs[g] for g in vector()})
                    for _ in range(u16()):
                        self.assertLess(u16(), inputs)
                        self.assertLess(u16(), count)
                    continue
                self.assertEqual(fmt, 2)
                size = 16 + 2 * len({glyphs[g] for g in vector()})
                backtrack = None
                for group in range(3):
                    classes = {}
                    for _ in range(u16()):
                        glyph, value = glyphs[u16()], u16()
                        self.assertEqual(classes.setdefault(glyph, value), value)
                    if group == 0:
                        backtrack = classes
                    if contextual and group == 2 and classes == backtrack:
                        continue
                    size += 4 + 6 * sum(bool(value) and classes.get(glyph - 1) != value
                                        for glyph, value in classes.items())
                sets = u16()
                size += sets * 2
                for _ in range(sets):
                    length = u16()
                    if not length:
                        continue
                    largest = max(largest, size)
                    size += length
                    start = pos
                    offsets = vector()
                    for offset in offsets:
                        self.assertEqual(pos, start + offset)
                        vector()
                        inputs = u16()
                        self.assertGreater(inputs, 0)
                        pos += 2 * (inputs - 1)
                        vector()
                        for _ in range(u16()):
                            self.assertLess(u16(), inputs)
                            self.assertLess(u16(), count)
                        chains += 1
                    self.assertEqual(pos, start + length)
        self.assertLess(largest, 65536)
        if contextual:
            self.assertTrue(token_lookups)
            self.assertLessEqual(token_lookups, set(active))
            # WorkshopLayout places all extension headers before the payload.
            # Both the lookup and the relative extension offsets are u16.
            headers.extend(native)
            offset = 2 + 2 * len(headers)
            extension = offset + sum(6 + 2 * parts + (2 if flags & 16 else 0) for parts, flags in headers)
            for parts, flags in headers:
                self.assertLess(offset, 65536)
                extension += 8 * parts
                self.assertLess(extension - 8 - offset, 65536)
                offset += 6 + 2 * parts + (2 if flags & 16 else 0)
        self.assertGreater(chains, 0 if synthetic_mode else 100000)
        self.assertEqual(pos, len(raw))


if __name__ == "__main__":
    unittest.main()
