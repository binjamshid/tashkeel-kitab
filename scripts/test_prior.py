"""The previous port may use descriptive glyph names or manifest-bound numeric IDs."""
import json
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from fontTools.ttLib import TTFont
from build_font import add_empty_glyph
from port_font import KITAB_SHA, ROOT, SOURCE_SHA
from refine_context import verify_prior


class PriorTests(unittest.TestCase):
    def test_numeric_names_alone_are_insufficient(self):
        with TemporaryDirectory() as scratch:
            font_path = Path(scratch) / "prior.ttf"
            prior = Path(scratch) / "prior-model.json"
            prior.write_bytes(b"{}")
            with TTFont(ROOT / "base/Kitab-Regular.woff2") as font:
                name = "tashkeel.port.0"
                order = font.getGlyphOrder().copy()
                add_empty_glyph(font, name, 1)
                font.setGlyphOrder(order + [name])
                font.flavor = None
                font.save(font_path)
            report = {
                "schema": 1, "outcome": "verified", "source_sha256": KITAB_SHA,
                "case_sha256": sha256(prior.read_bytes()).hexdigest(),
                "prediction_sha256": SOURCE_SHA,
                "outputs": {font_path.name: sha256(font_path.read_bytes()).hexdigest()},
                "checks": {font_path.name: {"native": 1, "predictions": 1}},
            }
            receipt = font_path.with_suffix(".json")
            with self.assertRaises(FileNotFoundError):
                verify_prior(font_path, prior)
            receipt.write_text(json.dumps(report))
            verify_prior(font_path, prior)
            for key in ("case_sha256", "source_sha256", "prediction_sha256", "outcome"):
                receipt.write_text(json.dumps(report | {key: "changed"}))
                with self.assertRaises(ValueError, msg=key):
                    verify_prior(font_path, prior)
            receipt.write_text(json.dumps(report))
            with font_path.open("ab") as f:
                f.write(b"changed")
            with self.assertRaises(ValueError):
                verify_prior(font_path, prior)


class ContextRoleTests(unittest.TestCase):
    def test_short_class_histories_cannot_introduce_nunation(self):
        from refine_context import supported_roles
        long = ([1, 2], 3, [], "ٍ")
        case = ([2], 3, [4], "ِ")
        self.assertEqual(supported_roles([([1], 2, [3], "ٍ"), ([1], 2, [], "ٌّ"), case, long]),
                         [case, long])
