"""Packaging controls use the public base as a stand-in, never as prediction evidence."""
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from make_font_trial import PLAIN_SHA, ROOT, generate


class TrialTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "KitabBayan-Regular.woff2"
        self.path.write_bytes((ROOT / "base/Kitab-Regular.woff2").read_bytes())
        self.receipt = self.path.with_suffix(".json")
        self.data = {
            "schema": 1, "family": "Kitab Bayan", "outcome": "verified", "source_sha256": PLAIN_SHA,
            "outputs": {self.path.name: PLAIN_SHA},
            "checks": {self.path.name: {"native": 8, "predictions": 230}},
        }
        self.receipt.write_text(json.dumps(self.data), encoding="utf-8")

    def test_both_fonts_and_the_script_are_self_contained(self):
        page = generate(self.path, PLAIN_SHA)
        self.assertEqual(generate(self.path, PLAIN_SHA), page)
        self.assertEqual(page.count(b"data:font/woff2;base64," + b64encode(self.path.read_bytes())), 2)
        script = page.split(b"<script>")[1].split(b"</script>")[0]
        self.assertIn(b"script-src 'sha256-" + b64encode(sha256(script).digest()) + b"'", page)
        for rule in (b"default-src 'none'", b"connect-src 'none'", b"form-action 'none'"):
            self.assertIn(rule, page)
        self.assertNotIn(b"<script src=", page)

    def test_changed_proof_and_incomplete_checks_stop_generation(self):
        with self.assertRaisesRegex(ValueError, "Unverified"):
            generate(self.path, "0" * 64)
        self.path.write_bytes(self.path.read_bytes() + b"changed")
        with self.assertRaisesRegex(ValueError, "Unverified"):
            generate(self.path, PLAIN_SHA)
        self.path.write_bytes((ROOT / "base/Kitab-Regular.woff2").read_bytes())
        for field, value in (("native", 7), ("predictions", 229), ("predictions", 230.5)):
            with self.subTest(field=field, value=value):
                controls = self.data["checks"][self.path.name] | {field: value}
                candidate = self.data | {"checks": {self.path.name: controls}}
                self.receipt.write_text(json.dumps(candidate), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, "Unverified"):
                    generate(self.path, PLAIN_SHA)

    def test_output_never_replaces_an_existing_file(self):
        out = self.path.with_suffix(".html")
        out.write_bytes(b"original")
        result = subprocess.run([sys.executable, "-B", ROOT / "scripts/make_font_trial.py", self.path,
                                 "--sha256", PLAIN_SHA, "--output", out], capture_output=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"FileExistsError", result.stderr)
        self.assertEqual(out.read_bytes(), b"original")
