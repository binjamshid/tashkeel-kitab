# Windowed onedir distribution. Run from the repository root (see desktop/README.md).
import hashlib
import os
from pathlib import Path
import shutil
import sys

from PyInstaller.config import CONF
from PyInstaller.utils.hooks import collect_submodules, copy_metadata

root = Path(SPECPATH).parent
name = "Tashkeel Workshop"
resources = [
    "base/Kitab-Regular.woff2",
    "dist/TashkeelKitab.ttf",
    "ios/Tests/Fixtures/EnginePredictions.json",
    "desktop/INSTALL.txt",
    "ios/Resources/OFL.txt",
    "ios/Resources/ArabicScorer-LICENSE.txt",
    "LICENSE",
]
datas = [(str(root / path), str(Path(path).parent)) for path in resources]
for package in ("fonttools", "uharfbuzz", "Brotli", "PySide6-Essentials", "shiboken6"):
    datas += copy_metadata(package)

# An optional rights-cleared contextual model is copied only by explicit builder choice.
if "WORKSHOP_MODEL" in os.environ:
    model = Path(os.environ["WORKSHOP_MODEL"]).resolve(strict=True)
    digest = hashlib.sha256(model.read_bytes()).hexdigest()
    if digest != os.environ.get("WORKSHOP_MODEL_SHA256"):
        raise ValueError("Supply the approved WORKSHOP_MODEL_SHA256 for this model")
    assets = Path(CONF["workpath"]) / "approved"
    assets.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(model, assets / "model.json")
    (assets / "model.sha256").write_text(digest, encoding="ascii")
    datas += [(str(assets / filename), "desktop") for filename in ("model.json", "model.sha256")]

a = Analysis(
    [str(root / "desktop/workshop_app.py")],
    pathex=[str(root / "scripts"), str(root / "desktop")],
    datas=datas,
    hiddenimports=collect_submodules("fontTools.ttLib.tables") + ["brotli"],
    # These modules hash their exact source to check the optional model.
    module_collection_mode={"case_grammar": "py", "sequence_grammar": "py"},
    excludes=["tkinter", "numpy", "sklearn", "matplotlib"],
)
pyz = PYZ(a.pure)
exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name=name, console=False, upx=False)
dist = COLLECT(exe, a.binaries, a.datas, name=name, upx=False)
if sys.platform == "darwin":
    app = BUNDLE(dist, name=name + ".app", bundle_identifier="binjamshid.TashkeelKitab.Workshop",
                 info_plist={"NSHighResolutionCapable": True})
