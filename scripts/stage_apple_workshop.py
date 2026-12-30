"""Make an isolated local Apple build input with an explicitly approved rule pack.

No update to the public fallback or the user's original fonts. The supplied hash
must come from a separate successful localized round-trip qualification.
"""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from export_workshop import ROOT, generate


def stage(directory, model, approved):
    if directory.exists() or directory.is_symlink() or not directory.parent.is_dir():
        raise ValueError("Choose a new build directory in an existing local folder")
    if directory.resolve().is_relative_to(ROOT):
        raise ValueError("Keep the private model build outside the checkout")
    pack, pin = generate(model)
    if sha256(pack).hexdigest() != approved:
        raise ValueError("Resource digest does not match the qualified pack")
    with TemporaryDirectory(dir=directory.parent) as folder:
        temp = Path(folder) / "stage"
        temp.mkdir()
        for name in ("base/Kitab-Regular.woff2", "dist/TashkeelKitab.ttf", "LICENSE"):
            dest = temp / name
            dest.parent.mkdir(exist_ok=True)
            shutil.copyfile(ROOT / name, dest)
        ios = temp / "ios"
        shutil.copytree(ROOT / "ios", ios, ignore=shutil.ignore_patterns(
            "DerivedData", "xcuserdata", "__pycache__", "*.xcuserstate", "*.xcarchive", "*.xcresult", ".DS_Store"))
        asset = ios / "Resources/WorkshopRules.br"
        original = sha256(asset.read_bytes()).hexdigest()
        asset.write_bytes(pack)
        (ios / "Shared/FontWorkshopPin.swift").write_bytes(pin)
        verifier = ios / "Tools/verify_offline.py"
        source = verifier.read_text(encoding="utf-8")
        if source.count(original) != 1:
            raise ValueError("Unrecognized original workshop pin")
        verifier.write_text(source.replace(original, approved), encoding="utf-8")
        temp.rename(directory)


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("--case-model", type=Path, required=True)
    p.add_argument("--approved", required=True, help="SHA-256 of the reviewed compressed pack")
    p.add_argument("--directory", required=True, type=Path)
    args = p.parse_args()
    stage(args.directory, args.case_model, args.approved)
