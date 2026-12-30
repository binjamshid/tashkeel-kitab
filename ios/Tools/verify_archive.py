#!/usr/bin/env python3
"""Check the real iOS archive. Run with uv run --no-project ios/Tools/verify_archive.py PATH."""
from __future__ import annotations

import argparse
import hashlib
import plistlib
import re
import subprocess

from verify_offline import check_assets
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FONT_HASH = "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"
IDENTIFIER = "binjamshid.TashkeelKitab"


def require(condition: bool, reason: str) -> None:
    if not condition:
        raise SystemExit(f"Archive check failed: {reason}")


def read_plist(file: Path) -> dict:
    with file.open("rb") as stream:
        return plistlib.load(stream)


def contents(file: Path) -> str:
    return hashlib.sha256(file.read_bytes()).hexdigest()


def validate_entitlements(entitlements: dict, identifier: str, team: str, prefix: str) -> None:
    permitted = {"application-identifier", "com.apple.developer.team-identifier",
                 "keychain-access-groups", "get-task-allow", "beta-reports-active"}
    require(not (set(entitlements) - permitted), "unrequested entitlement")
    require(bool(team) and entitlements.get("com.apple.developer.team-identifier") == team,
            "unexpected signing team")
    identity = f"{prefix}.{identifier}"
    require(bool(prefix) and entitlements.get("application-identifier") == identity,
            "missing or mismatched signing identifier")
    groups = entitlements.get("keychain-access-groups", [])
    require(groups in ([], [identity]), "unexpected keychain group")


def check_signing(bundle: Path, expect_signed: bool, team: str = "", prefix: str = "") -> None:
    result = subprocess.run(["codesign", "--display", str(bundle)], capture_output=True)
    if result.returncode:
        require(b"code object is not signed at all" in result.stderr, f"unknown signature state for {bundle.name}")
        require(not expect_signed, f"unexpected unsigned product {bundle.name}")
        require(not (bundle / "embedded.mobileprovision").exists(), "profile inside unsigned product")
        print(f"{bundle.name}  unsigned")
        return
    require(expect_signed, f"unexpected signature on {bundle.name}")
    subprocess.run(["codesign", "--verify", "--strict", str(bundle)], check=True)
    raw = subprocess.check_output(["codesign", "--display", "--entitlements", "-", "--xml", str(bundle)],
                                  stderr=subprocess.DEVNULL)
    entitlements = plistlib.loads(raw) if raw else {}
    validate_entitlements(entitlements, read_plist(bundle / "Info.plist")["CFBundleIdentifier"], team, prefix)
    print(f"{bundle.name}  signed and checked")


def check_symbols(executable: Path, symbols: Path) -> None:
    def uuids(path: Path) -> set[tuple[str, str]]:
        output = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", str(path)], text=True)
        return set(re.findall(r"UUID: ([0-9a-fA-F-]{36}) \(([^)]+)\)", output))
    binary = uuids(executable)
    require(bool(binary) and binary == uuids(symbols), f"symbol UUID mismatch for {executable.name}")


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
    resources = ROOT / "ios" / "Resources"
    require(contents(bundle / "OFL.txt") == contents(resources / "OFL.txt"), "OFL notice drift")
    manifest = read_plist(bundle / "PrivacyInfo.xcprivacy")
    require(manifest == read_plist(resources / "PrivacyInfo.xcprivacy"), "manifest drift")
    require(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyCollectedDataTypes"],
            "unexpected data collection")
    check_assets(bundle, extension=kind == "XPC!")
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
    parser.add_argument("--signed", action="store_true", help="Expect and verify provisioning signatures")
    parser.add_argument("--team", default="", help="Expected Apple developer team, required with --signed")
    parser.add_argument("--app-id-prefix", help="Expected App ID prefix, defaults to the specified team")
    parser.add_argument("--version", help="Expected release version, required with --build")
    parser.add_argument("--build", help="Expected release build number, required with --version")
    args = parser.parse_args()
    if args.signed and not args.team:
        parser.error("--signed requires --team")
    if not args.signed and (args.team or args.app_id_prefix):
        parser.error("Pass --signed to check an expected team or App ID prefix")
    if (args.version is None) != (args.build is None):
        parser.error("--version and --build must be passed together")
    if args.version == "0.0.0":
        parser.error("--version cannot be the 0.0.0 placeholder")
    archive = args.archive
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
    if args.version is not None:
        for label, info in (("app", app_info), ("extension", ext_info), ("archive metadata", archive_info)):
            require(info.get("CFBundleShortVersionString") == args.version,
                    f"{label} CFBundleShortVersionString must equal {args.version!r}")
            require(info.get("CFBundleVersion") == args.build,
                    f"{label} CFBundleVersion must equal {args.build!r}")
        for label, info in (("app", app_info), ("extension", ext_info)):
            require(info.get("ITSAppUsesNonExemptEncryption") is False,
                    f"{label} ITSAppUsesNonExemptEncryption must be explicitly boolean false")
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
        check_symbols(product / read_plist(product / "Info.plist")["CFBundleExecutable"], dsym)
        check_signing(product, args.signed, args.team, args.app_id_prefix or args.team)
    print("Verified device products, localization, symbols, original font, notices and keyboard access.")


if __name__ == "__main__":
    main()
