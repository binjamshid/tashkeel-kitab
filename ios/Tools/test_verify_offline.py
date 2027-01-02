import shutil
import tempfile
import unittest
from pathlib import Path

from verify_offline import check_assets, SHARED, APP_ONLY, ROOT


class OfflineResourcesTests(unittest.TestCase):
    def test_absent_substituted_or_misplaced_resources_block_delivery(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in SHARED:
                shutil.copyfile(ROOT / "ios/Resources" / name, root / name)
            check_assets(root, extension=True)
            with self.assertRaisesRegex(ValueError, "missing"):
                check_assets(root, extension=False)
            for name in APP_ONLY:
                source = "base" if name == "Kitab-Regular.woff2" else "ios/Resources"
                shutil.copyfile(ROOT / source / name, root / name)
            check_assets(root, extension=False)
            with self.assertRaisesRegex(ValueError, "unexpected"):
                check_assets(root, extension=True)
            (root / "ArabicScorer.bin").write_bytes(b"corrupted")
            with self.assertRaisesRegex(ValueError, "digest"):
                check_assets(root, extension=False)

    def test_sample_is_pinned_and_excluded_from_the_keyboard(self):
        self.assertEqual(APP_ONLY["Kitab-Regular.woff2"],
                         "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c")
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in SHARED:
                shutil.copyfile(ROOT / "ios/Resources" / name, root / name)
            (root / "Kitab-Regular.woff2").write_bytes(b"not a sample")
            with self.assertRaisesRegex(ValueError, "unexpected"):
                check_assets(root, extension=True)

    def test_cited_grammar_and_credit_are_app_only_and_inseparable(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in SHARED:
                shutil.copyfile(ROOT / "ios/Resources" / name, root / name)
            for name in ("VerseGrammar.json", "MASAQ-LICENSE.txt"):
                self.assertIn(name, APP_ONLY)
                source = ROOT / "ios/Resources" / name
                target = root / name
                shutil.copyfile(source, target)
                with self.assertRaisesRegex(ValueError, "app-only"):
                    check_assets(root, extension=True)
                target.unlink()
                target.symlink_to(root / "missing")
                with self.assertRaisesRegex(ValueError, "app-only"):
                    check_assets(root, extension=True)
                target.unlink()

    def test_unpinned_analysis_weights_never_load(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            for name in ("ArabicSentence.bin", "ArabicSyntax.bin", "KitabBayan-Regular.ttf"):
                if name in APP_ONLY:
                    continue
                asset = root / name
                asset.write_bytes(b"untrusted")
                for extension in (False, True):
                    with self.assertRaisesRegex(ValueError, "unexpected"):
                        check_assets(root, extension=extension)
                asset.unlink()
