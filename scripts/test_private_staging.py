"""Check app-only memberships and corrupt provider failures without a corpus."""
from hashlib import sha256
import json
from pathlib import Path
import tempfile
import unittest

from stage_apple_workshop import ROOT, add_providers, add_resource


class LocalStaging(unittest.TestCase):
    def setUp(self):
        import shutil
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.folder = Path(self.tmp.name)
        self.ios = self.folder / "ios"
        for key in ["Shared/ArabicProviders.swift", "Tashkeel.xcodeproj/project.pbxproj", "Tools/verify_offline.py"]:
            path = self.ios / key
            path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / "ios" / key, path)
        (self.ios / "Resources").mkdir()
        self.file = self.folder / "local.bin"

    def test_missing_mismatched_and_damaged_inputs(self):
        digest = "0" * 64
        for data in [b"x", b"TKBIDI01" + bytes(4_567_518)]:
            self.file.write_bytes(data)
            with self.assertRaises(ValueError):
                add_providers(self.ios, {"sentence": (self.file, digest)})
        with self.assertRaises(ValueError):
            add_providers(self.ios, {"sentence": (None, digest)})
        self.assertFalse(list((self.ios / "Resources").iterdir()))

    def test_unpaired_selection(self):
        data = json.dumps({"provider": "bad"}).encode()
        self.file.write_bytes(data)
        with self.assertRaisesRegex(ValueError, "Unpaired"):
            add_providers(self.ios, {"selection": (self.file, sha256(data).hexdigest())})
        self.assertFalse(list((self.ios / "Resources").iterdir()))

    def test_app_membership_and_no_overwrite(self):
        data = b"TKSYNT01" + bytes(2_455_220)
        self.file.write_bytes(data)
        digest = sha256(data).hexdigest()
        add_providers(self.ios, {"syntax": (self.file, digest)})
        project = (self.ios / "Tashkeel.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(project.count("ArabicSyntax.bin in Resources"), 2)
        self.assertIn('syntaxPin: String? = "' + digest + '"', (self.ios / "Shared/ArabicProviders.swift").read_text())
        self.assertIn('"ArabicSyntax.bin": "' + digest + '"', (self.ios / "Tools/verify_offline.py").read_text())
        with self.assertRaises(FileExistsError):
            add_resource(self.ios, "ArabicSyntax.bin", data, digest)

    def test_prefix_predictor_separate_memberships(self):
        data = b"TKKEYS01" + bytes(621_534)
        self.file.write_bytes(data)
        digest = sha256(data).hexdigest()
        add_providers(self.ios, {"keyboard": (self.file, digest)})
        project = (self.ios / "Tashkeel.xcodeproj/project.pbxproj").read_text()
        self.assertEqual(project.count("ArabicKeys.bin in Resources"), 6)
        self.assertIn('keyboardPin: String? = "' + digest + '"', (self.ios / "Shared/ArabicProviders.swift").read_text())
        verifier = (self.ios / "Tools/verify_offline.py").read_text()
        self.assertIn('"ArabicKeys.bin": "' + digest + '"', verifier.split("APP_ONLY = {")[0])

    def test_equal_size_prefix_and_sentence_layouts_are_not_interchangeable(self):
        prefix = b"TKKEYS03" + bytes(4_567_518)
        editor = b"TKBIDI01" + prefix[8:]
        for name, wrong in [("sentence", prefix), ("keyboard", editor), ("keyboard", prefix[:-2])]:
            self.file.write_bytes(wrong)
            with self.assertRaises(ValueError):
                add_providers(self.ios, {name: (self.file, sha256(wrong).hexdigest())})
            self.assertFalse(list((self.ios / "Resources").iterdir()))
        self.file.write_bytes(prefix)
        pin = sha256(prefix).hexdigest()
        add_providers(self.ios, {"keyboard": (self.file, pin)})
        self.assertEqual((self.ios / "Resources/ArabicKeys.bin").read_bytes(), prefix)
        self.assertIn('"ArabicKeys.bin": "' + pin + '"', (self.ios / "Tools/verify_offline.py").read_text().split("APP_ONLY = {")[0])

    def test_wider_prefix_requires_its_own_magic_size_and_pin(self):
        data = b"TKKEYS02" + bytes(1_671_198)
        for wrong in (data[:621_542], b"TKKEYS01" + data[8:], data[:-2]):
            self.file.write_bytes(wrong)
            with self.assertRaises(ValueError):
                add_providers(self.ios, {"keyboard": (self.file, sha256(wrong).hexdigest())})
            self.assertFalse(list((self.ios / "Resources").iterdir()))
        self.file.write_bytes(data)
        digest = sha256(data).hexdigest()
        add_providers(self.ios, {"keyboard": (self.file, digest)})
        self.assertEqual((self.ios / "Resources/ArabicKeys.bin").read_bytes(), data)
        self.assertIn(digest, (self.ios / "Shared/ArabicProviders.swift").read_text())

    def test_temporary_stage_does_not_inherit_old_source_file_timestamps(self):
        import os
        from unittest.mock import patch
        import stage_apple_workshop as staging

        source = self.folder / "source"
        output = self.folder / "copy"
        fixture = "ios/Tests/Fixtures/EnginePredictions.json"
        for name in ("base/Kitab-Regular.woff2", "dist/TashkeelKitab.ttf", "LICENSE", fixture,
                     "ios/Shared/FontWorkshopPin.swift", "ios/Resources/WorkshopRules.br", "ios/Tools/verify_offline.py"):
            path = source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"original")
        (source / "ios/Tools/verify_offline.py").write_text(sha256(b"original").hexdigest())
        os.utime(source / fixture, (1, 1))
        with patch.object(staging, "ROOT", source), patch.object(staging, "generate", return_value=(b"new", b"pin")):
            staging.stage(output, self.file, sha256(b"new").hexdigest())
        self.assertEqual((source / fixture).stat().st_mtime, 1)
        self.assertEqual((output / fixture).read_bytes(), b"original")
        self.assertGreater((output / fixture).stat().st_mtime, 1)
        self.assertEqual((output / "ios/Shared/FontWorkshopPin.swift").read_bytes(), b"pin")
