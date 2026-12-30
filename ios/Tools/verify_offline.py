"""Check independently embedded assets in an actual app and its keyboard."""
import argparse
from hashlib import sha256
from pathlib import Path
import plistlib

ROOT = Path(__file__).resolve().parents[2]
SHARED = {
    "ArabicScorer.bin": "ba6262b6078fd4c7141678c038010f419c39acb9f7f082e8119fe9f295daf3ad",
    "ArabicScorer-LICENSE.txt": "e9fe052b01607abc7d4d891702a76c3066010ff6d7984ba506d0ce2828f87666",
}
APP_ONLY = {
    "ArabicScorer-policy.json": "17da34e6fb7826325dc5d597c78018a9cd362bff11f79d511009d29769b2c7c2",
    "tanzil-plain.txt": "99e5c6c43076f63aa81f9f22e5017dce477ee6d912bfb2a6b57c0c7931f4edfc",
    "Witnesses.json": "995f236bd392f089f0a3b87dd080a46af8be1253927767f1644183b831104d03",
    "WorkshopRules.br": "e568880c9a44429abcfac6aa5d5aaa7fb059ad1394f527910cdf16ac64ba3968",
}


def check_assets(bundle, *, extension):
    for name in ("KitabBayan-Regular.ttf", "ArabicSentence.bin", "ArabicSelection.json", "ArabicSyntax.bin", "ArabicKeys.bin"):
        path = bundle / name
        if name not in APP_ONLY and name not in SHARED and (path.exists() or path.is_symlink()):
            raise ValueError(f"unexpected unpinned asset {name}")
    if extension and any((bundle / name).exists() for name in APP_ONLY):
        raise ValueError("unexpected app-only assets in the keyboard")
    for name, checksum in (SHARED if extension else SHARED | APP_ONLY).items():
        path = bundle / name
        if path.is_symlink() or not path.is_file():
            raise ValueError(f"missing local resource {name}")
        if sha256(path.read_bytes()).hexdigest() != checksum:
            raise ValueError(f"incorrect digest for {name}")


def check_app(app):
    keyboard, = (app / "PlugIns").glob("*.appex")
    for path in (app, keyboard):
        info = plistlib.loads((path / "Info.plist").read_bytes())
        suffix = ".Keyboard" if path == keyboard else ""
        if info["CFBundleIdentifier"] != "binjamshid.TashkeelKitab" + suffix:
            raise ValueError("wrong bundle")
        if suffix and info["NSExtension"]["NSExtensionAttributes"]["RequestsOpenAccess"] is not False:
            raise ValueError("Full Access requested")
        if sha256((path / "TashkeelKitab.ttf").read_bytes()).hexdigest() != (
            "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"
        ):
            raise ValueError("wrong pinned font")
        check_assets(path, extension=bool(suffix))
    print("Verified local assets in both bundles and RequestsOpenAccess=false")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    check_app(parser.parse_args().app)
