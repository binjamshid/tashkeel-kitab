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
                shutil.copyfile(ROOT / "ios/Resources" / name, root / name)
            check_assets(root, extension=False)
            with self.assertRaisesRegex(ValueError, "unexpected"):
                check_assets(root, extension=True)
            (root / "ArabicScorer.bin").write_bytes(b"corrupted")
            with self.assertRaisesRegex(ValueError, "digest"):
                check_assets(root, extension=False)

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
