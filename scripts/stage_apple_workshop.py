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


def add_editor_font(ios, path):
    # An isolated research build may include the verified proof as an
    # app-only prior. Neither the extension nor the pinned TTF changes.
    pins = {
        16_601_512: "211a3f00cb462ce6c5b3bf86a46a7fabee40c71f0932c23b6c4270f43504ccd7",
        16_772_212: "e94262151e81440e2c5de27ec734e0e9db5db61fcc244d575608e622f705ebcb",
    }
    digest = pins.get(path.stat().st_size)
    if digest is None:
        raise ValueError("Unexpected editor face size")
    data = path.read_bytes()
    if pins.get(len(data)) != digest or sha256(data).hexdigest() != digest:
        raise ValueError("Unqualified editor face")
    name = "KitabBayan-Regular.ttf"
    (ios / "Resources" / name).write_bytes(data)
    project = ios / "Tashkeel.xcodeproj/project.pbxproj"
    text = project.read_text()
    # Clone the app resource membership only. Reject project drift.
    entry = "99961E3D46059A4FC136511E"
    membership = "B0E5ABAB7B7D5E7FE3E80C7B"
    output = []
    for line in text.splitlines(keepends=True):
        if line.lstrip().startswith((entry, membership)) and "WorkshopRules.br" in line:
            output.append(line.replace(entry, "CF91AA94CB5118C97CD923AC")
                          .replace(membership, "B74F78DF32A99B69C984AD8D")
                          .replace("WorkshopRules.br", name))
        output.append(line)
    result = "".join(output)
    if result.count("CF91AA94CB5118C97CD923AC") != 3 or result.count("B74F78DF32A99B69C984AD8D") != 2:
        raise ValueError("Unexpected Xcode resource membership")
    project.write_text(result)
    verifier = ios / "Tools/verify_offline.py"
    verifier.write_text(verifier.read_text().replace("APP_ONLY = {", 'APP_ONLY = {\n    "' + name + '": "' + digest + '",'))


def stage(directory, model, approved, editor_font=None):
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
        if editor_font is not None:
            add_editor_font(ios, editor_font)
        temp.rename(directory)


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("--case-model", type=Path, required=True)
    p.add_argument("--approved", required=True, help="SHA-256 of the reviewed compressed pack")
    p.add_argument("--directory", required=True, type=Path)
    p.add_argument("--editor-font", type=Path, help="optional qualified Kitab Bayan proof")
    args = p.parse_args()
    stage(args.directory, args.case_model, args.approved, args.editor_font)
