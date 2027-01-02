"""Make an isolated local Apple build input with an explicitly approved rule pack.

No update to the public fallback or the user's original fonts. The supplied hash
must come from a separate successful localized round-trip qualification.
"""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
import json
import shutil
from tempfile import TemporaryDirectory

from export_workshop import ROOT, generate


def add_editor_font(ios, path):
    # An isolated research build may include the verified proof as an
    # app-only prior. Neither the extension nor the pinned TTF changes.
    pins = {
        16_601_512: "211a3f00cb462ce6c5b3bf86a46a7fabee40c71f0932c23b6c4270f43504ccd7",
        16_772_212: "e94262151e81440e2c5de27ec734e0e9db5db61fcc244d575608e622f705ebcb",
        16_845_448: "65b037dd6ac8e97c9f38322dd334868a49d4b05cdf1c849e3dd55c905c4b2239",
        16_818_644: "24d6b4b162947860f49449f5a8cf556e1f32ab3c371c0d8b1782565c12558df0",
    }
    digest = pins.get(path.stat().st_size)
    if digest is None:
        raise ValueError("Unexpected editor face size")
    data = path.read_bytes()
    if pins.get(len(data)) != digest or sha256(data).hexdigest() != digest:
        raise ValueError("Unqualified editor face")
    add_resource(ios, "KitabBayan-Regular.ttf", data, digest)


def add_resource(ios, name, data, digest, *, shared=False):
    if sha256(data).hexdigest() != digest:
        raise ValueError("Resource digest drift")
    with (ios / "Resources" / name).open("xb") as output:
        output.write(data)
    ref = sha256(("file/" + name).encode()).hexdigest().upper()[:24]
    project = ios / "Tashkeel.xcodeproj/project.pbxproj"
    text = project.read_text()
    # The small prefix model has the same membership as ArabicScorer.
    # All other additional resources belong to the app alone.
    if shared:
        template = "ArabicScorer.bin"
        entry = "C9AB95C1FD7502EDA2620C0A"
        members = ("7ABE24B5B61882838378D50F", "C8F9EDAB2BC2CEE4179D359C", "C48ACCA49FECF621D983BA86")
    else:
        template = "WorkshopRules.br"
        entry = "99961E3D46059A4FC136511E"
        members = ("B0E5ABAB7B7D5E7FE3E80C7B",)
    builds = {old: sha256((old + "/" + name).encode()).hexdigest().upper()[:24] for old in members}
    output = []
    for line in text.splitlines(keepends=True):
        if line.lstrip().startswith((entry, *members)) and template in line:
            clone = line.replace(entry, ref).replace(template, name)
            for old, new in builds.items():
                clone = clone.replace(old, new)
            output.append(clone)
        output.append(line)
    result = "".join(output)
    if result.count(ref) != len(members) + 2 or any(result.count(item) != 2 for item in builds.values()):
        raise ValueError("Unexpected Xcode resource membership")
    project.write_text(result)
    verifier = ios / "Tools/verify_offline.py"
    marker = "SHARED = {" if shared else "APP_ONLY = {"
    content = verifier.read_text()
    if content.count(marker) != 1:
        raise ValueError("Unexpected verification manifest")
    verifier.write_text(content.replace(marker, marker + f'\n    "{name}": "{digest}",'))


def add_providers(ios, providers):
    pins = ios / "Shared/ArabicProviders.swift"
    source = pins.read_text()
    for key, name, size, magic in (
        ("sentence", "ArabicSentence.bin", 4_567_526, b"TKBIDI01"),
        ("selection", "ArabicSelection.json", 128_000, None),
        ("syntax", "ArabicSyntax.bin", 2_455_228, b"TKSYNT01"),
        ("keyboard", "ArabicKeys.bin", 621_542, b"TKKEYS01"),
    ):
        path, digest = providers.get(key, (None, None))
        if path is None and digest is None:
            continue
        if key == "keyboard" and path and path.is_file():
            size = path.stat().st_size
            magic = {621_542: b"TKKEYS01", 1_671_206: b"TKKEYS02", 4_567_526: b"TKKEYS03"}.get(size)
            if magic is None:
                raise ValueError("Unknown keyboard layout")
        if not path or not digest or not path.is_file() or not 0 < path.stat().st_size <= size:
            raise ValueError(f"Missing or invalid {key} resource or digest")
        data = path.read_bytes()
        if sha256(data).hexdigest() != digest or (magic and (len(data) != size or not data.startswith(magic))):
            raise ValueError(f"Unqualified {key} resource")
        if key == "selection":
            tree = json.loads(data)
            if not providers.get("sentence", (None, None))[1] or tree.get("provider") != providers["sentence"][1]:
                raise ValueError("Unpaired selection policy")
        pattern = f"static let {key}Pin: String? = nil"
        if source.count(pattern) != 1:
            raise ValueError("Unexpected build pin")
        source = source.replace(pattern, pattern[:-3] + '"' + digest + '"')
        add_resource(ios, name, data, digest, shared=key == "keyboard")
    pins.write_text(source)


def stage(directory, model, approved, editor_font=None, *, providers=None, syntax_license=None):
    if directory.exists() or directory.is_symlink() or not directory.parent.is_dir():
        raise ValueError("Choose a new build directory in an existing local folder")
    if directory.resolve().is_relative_to(ROOT):
        raise ValueError("Keep the private model build outside the checkout")
    use_syntax = providers and providers.get("syntax", (None, None))[0] is not None
    if use_syntax and not syntax_license:
        raise ValueError("Include the original Arabic PADT r2.17 license with the syntax experiment")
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
        # Preserve bytes and permissions, not an old checkout timestamp.
        # Age-based temporary cleanup can otherwise remove just the fixtures
        # and unchanged Swift files from a freshly created build directory.
        shutil.copytree(ROOT / "ios", ios, copy_function=shutil.copy, ignore=shutil.ignore_patterns(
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
        if providers:
            add_providers(ios, providers)
        if use_syntax:
            add_resource(ios, "ArabicSyntax-LICENSE.txt", syntax_license.read_bytes(),
                         "79e211ff70191c7f5cf0e33a8cf2bfa5799318d51ae7a5fd1a065abcb3e3ab05")
        temp.rename(directory)


if __name__ == "__main__":
    p = ArgumentParser(description=__doc__)
    p.add_argument("--case-model", type=Path, required=True)
    p.add_argument("--approved", required=True, help="SHA-256 of the reviewed compressed pack")
    p.add_argument("--directory", required=True, type=Path)
    p.add_argument("--editor-font", type=Path, help="optional qualified Kitab Bayan proof")
    names = ("sentence", "selection", "syntax", "keyboard")
    for name in names:
        p.add_argument("--" + name, type=Path, help="optional local development resource")
        p.add_argument("--" + name + "-sha256", help="independently measured SHA-256")
    p.add_argument("--syntax-license", type=Path, help="original UD Arabic PADT r2.17 LICENSE.txt")
    args = p.parse_args()
    stage(args.directory, args.case_model, args.approved, args.editor_font, syntax_license=args.syntax_license,
          providers={k: (getattr(args, k), getattr(args, k + "_sha256")) for k in names})
