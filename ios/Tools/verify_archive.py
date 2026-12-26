#!/usr/bin/env python3
"""Check the real iOS archive. Run with uv run --no-project ios/Tools/verify_archive.py PATH."""
from __future__ import annotations

import argparse
import hashlib
import plistlib
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FONT_HASH = "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"
IDENTIFIER = "com.binjamshid.TashkeelKitab"


def require(condition: bool, reason: str) -> None:
    if not condition:
        raise SystemExit(f"Archive check failed: {reason}")


def read_plist(file: Path) -> dict:
    with file.open("rb") as stream:
        return plistlib.load(stream)


def contents(file: Path) -> str:
    return hashlib.sha256(file.read_bytes()).hexdigest()


def check_product(bundle: Path, identifier: str, kind: str) -> dict:
    info = read_plist(bundle / "Info.plist")
    require(info["CFBundleIdentifier"] == identifier, f"unexpected target {identifier}")
    require(info["CFBundlePackageType"] == kind, f"incorrect package type in {bundle.name}")
    require(info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "expected iPhoneOS product")
    require(set(info["UIDeviceFamily"]) == {1, 2}, "iPhone and iPad support required")
    require(info["MinimumOSVersion"] == "17.0", "deployment target drift")
    exe = bundle / info["CFBundleExecutable"]
    arch = subprocess.check_output(["xcrun", "lipo", "-archs", str(exe)], text=True).split()
    require(arch == ["arm64"], f"unexpected device slices {arch}")
    require(contents(bundle / "TashkeelKitab.ttf") == FONT_HASH, "wrong bundled font")
    require(contents(bundle / "LICENSE.txt") == contents(ROOT / "LICENSE"), "MIT notice drift")
    for name in ("OFL.txt", "PrivacyInfo.xcprivacy"):
        require(contents(bundle / name) == contents(ROOT / "ios" / "Resources" / name), f"{name} drift")
    manifest = read_plist(bundle / "PrivacyInfo.xcprivacy")
    require(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyCollectedDataTypes"],
            "unexpected data collection")
    for language in ("ar", "en"):
        directory = bundle / f"{language}.lproj"
        require(bool(read_plist(directory / "InfoPlist.strings").get("CFBundleDisplayName")),
                f"missing {language} display name")
        require(bool(read_plist(directory / "Localizable.strings")), f"empty {language} catalogue")
    for path in bundle.rglob("*"):
        require(path.suffix not in {".swift", ".py", ".tsv", ".xctest", ".woff2", ".mp4", ".js"},
                f"unexpected resource {path.name}")
    print(f"{bundle.name}  {identifier}  {info['MinimumOSVersion']}+  {','.join(arch)}")
    return info


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    archive = parser.parse_args().archive
    products = archive / "Products" / "Applications"
    apps = list(products.glob("*.app"))
    require(len(apps) == 1, "expected exactly one archived application")
    app = apps[0]
    archive_info = read_plist(archive / "Info.plist")["ApplicationProperties"]
    require(archive_info["CFBundleIdentifier"] == IDENTIFIER, "archive identifier differs")
    app_info = check_product(app, IDENTIFIER, "APPL")
    require((app / "Assets.car").is_file(), "missing compiled app icon")
    extensions = list((app / "PlugIns").glob("*.appex"))
    require(len(extensions) == 1, "expected exactly one embedded keyboard")
    extension = extensions[0]
    ext_info = check_product(extension, f"{IDENTIFIER}.Keyboard", "XPC!")
    for key in ("CFBundleShortVersionString", "CFBundleVersion"):
        require(app_info[key] == ext_info[key], f"{key} differs between app and extension")
    config = ext_info["NSExtension"]
    require(config["NSExtensionPointIdentifier"] == "com.apple.keyboard-service", "wrong extension point")
    require(config["NSExtensionPrincipalClass"] == "TashkeelKeyboard.KeyboardViewController",
            "wrong keyboard principal class")
    attrs = config["NSExtensionAttributes"]
    require(attrs["PrimaryLanguage"] == "ar" and attrs["PrefersRightToLeft"] is True, "expected Arabic RTL")
    require(attrs["RequestsOpenAccess"] is False and attrs["IsASCIICapable"] is False,
            "keyboard access or advertised input capabilities changed")
    for product in (app, extension):
        dsym = archive / "dSYMs" / (product.name + ".dSYM")
        require(dsym.is_dir(), f"missing {product.name} archive symbols")
    print("Verified device products, localization, symbols, original font, notices and keyboard access.")


if __name__ == "__main__":
    main()
