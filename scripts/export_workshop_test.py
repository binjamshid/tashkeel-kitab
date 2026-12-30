"""Focused pack checks. Run alongside export_workshop.py with its pinned dependencies."""
import hashlib
import struct
import unittest

import brotli
from fontTools.ttLib import TTFont

from export_workshop import BASE_SHA, PACK, PIN, ROOT, pinned


class WorkshopTest(unittest.TestCase):
    def test_pin_and_mutation(self):
        data = brotli.decompress(PACK.read_bytes())
        pin = PIN.read_text()
        self.assertIn(str(len(data)), pin)
        self.assertIn(hashlib.sha256(data).hexdigest(), pin)
        self.assertNotIn(hashlib.sha256(data[:-1]).hexdigest(), pin)
        with self.assertRaisesRegex(ValueError, "digest"):
            pinned(PACK, BASE_SHA)

    def test_read_every_rule_against_kitab_symbols(self):
        raw = brotli.decompress(PACK.read_bytes())
        self.assertEqual(raw[:4], b"TKP1")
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
        extra = u16()
        self.assertEqual(extra, 761)
        glyphs += list(range(n, n + extra))
        self.assertEqual(vector(), list(range(33, 55)))
        count = u16()
        self.assertEqual(count, 55)
        chains = 0
        largest = 0
        for _ in range(count):
            kind, flags, parts = u16(), u16(), u16()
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
                    continue
                self.assertEqual(kind, 6)
                fmt = u16()
                if fmt == 3:
                    for _ in range(3):
                        for _ in range(u16()):
                            self.assertTrue({glyphs[g] for g in vector()})
                    for _ in range(u16()):
                        u16()
                        self.assertLess(u16(), count)
                    continue
                self.assertEqual(fmt, 2)
                size = 16 + 2 * len({glyphs[g] for g in vector()})
                for _ in range(3):
                    classes = {}
                    for _ in range(u16()):
                        glyph, value = glyphs[u16()], u16()
                        self.assertEqual(classes.setdefault(glyph, value), value)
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
        self.assertGreater(chains, 100000)
        self.assertEqual(pos, len(raw))


if __name__ == "__main__":
    unittest.main()
