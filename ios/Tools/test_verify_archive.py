"""Regression checks for the device archive verifier, independent of signing credentials."""
import io
import plistlib
import subprocess
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch

import verify_archive as verifier


class ArchiveCheckTests(unittest.TestCase):
    def test_wrong_symbols_are_rejected(self):
        with patch.object(verifier.subprocess, "check_output", side_effect=[
            "UUID: 00000000-0000-0000-0000-000000000001 (arm64) executable",
            "UUID: 00000000-0000-0000-0000-000000000002 (arm64) symbols",
        ]):
            with self.assertRaisesRegex(SystemExit, "UUID"):
                verifier.check_symbols(Path("app"), Path("app.dSYM"))

    def test_unknown_codesign_error_is_not_proof_of_an_unsigned_product(self):
        result = subprocess.CompletedProcess([], 1, stdout=b"", stderr=b"invalid bundle")
        with patch.object(verifier.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(SystemExit, "signature"):
                verifier.check_signing(Path("app"), expect_signed=False)

    def test_explicit_unsigned_result(self):
        result = subprocess.CompletedProcess([], 1, stdout=b"", stderr=b"code object is not signed at all")
        with patch.object(verifier.subprocess, "run", return_value=result):
            verifier.check_signing(Path("app"), expect_signed=False)
            with self.assertRaisesRegex(SystemExit, "unsigned"):
                verifier.check_signing(Path("app"), expect_signed=True)

    def test_signed_entitlements_must_match_the_expected_team_prefix_and_keychain(self):
        identifier = verifier.IDENTIFIER + ".Keyboard"
        identity = "TSTPREFIX1." + identifier
        expected = {
            "application-identifier": identity,
            "com.apple.developer.team-identifier": "TEAMONE001",
            "keychain-access-groups": [identity],
        }
        verifier.validate_entitlements(expected, identifier, "TEAMONE001", "TSTPREFIX1")
        for key, invalid in [
            ("com.apple.developer.team-identifier", "TEAMTWO002"),
            ("application-identifier", "OTHERTM001." + identifier),
            ("application-identifier", "TSTPREFIX1." + verifier.IDENTIFIER),
            ("keychain-access-groups", ["TSTPREFIX1.shared"]),
            ("keychain-access-groups", [identity, "TSTPREFIX1.shared"]),
        ]:
            with self.subTest(key=key, invalid=invalid), self.assertRaises(SystemExit):
                verifier.validate_entitlements({**expected, key: invalid}, identifier, "TEAMONE001", "TSTPREFIX1")

    def test_unrequested_entitlements_are_rejected(self):
        data = plistlib.dumps({"com.apple.security.application-groups": ["fixture"]})
        signed = subprocess.CompletedProcess([], 0, stdout=b"", stderr=b"")
        with patch.object(verifier.subprocess, "run", return_value=signed), \
                patch.object(verifier.subprocess, "check_output", return_value=data), \
                patch.object(verifier, "read_plist", return_value={"CFBundleIdentifier": verifier.IDENTIFIER}):
            with self.assertRaisesRegex(SystemExit, "entitlement"):
                verifier.check_signing(Path("app"), expect_signed=True)


class ReleaseArchiveTests(unittest.TestCase):
    release_args = ("--version", "1.0.0", "--build", "2")

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.archive = Path(directory.name) / "Test.xcarchive"
        self.app = self.archive / "Products" / "Applications" / "Test.app"
        self.extension = self.app / "PlugIns" / "Keyboard.appex"
        self.extension.mkdir(parents=True)
        (self.app / "Assets.car").touch()
        for product in (self.app, self.extension):
            (self.archive / "dSYMs" / (product.name + ".dSYM")).mkdir(parents=True)

        self.archive_info = {
            "CFBundleIdentifier": verifier.IDENTIFIER,
            "CFBundleShortVersionString": "1.0.0",
            "CFBundleVersion": "2",
        }
        self.app_info = {
            **self.archive_info,
            "CFBundleExecutable": "Test",
            "ITSAppUsesNonExemptEncryption": False,
        }
        self.extension_info = {
            **self.app_info,
            "CFBundleIdentifier": verifier.IDENTIFIER + ".Keyboard",
            "CFBundleExecutable": "Keyboard",
            "NSExtension": {
                "NSExtensionPointIdentifier": "com.apple.keyboard-service",
                "NSExtensionPrincipalClass": "TashkeelKeyboard.KeyboardViewController",
                "NSExtensionAttributes": {
                    "PrimaryLanguage": "ar",
                    "PrefersRightToLeft": True,
                    "RequestsOpenAccess": False,
                    "IsASCIICapable": False,
                },
            },
        }

    def verify(self, *flags):
        for bundle, info in (
            (self.archive, {"ApplicationProperties": self.archive_info}),
            (self.app, self.app_info),
            (self.extension, self.extension_info),
        ):
            (bundle / "Info.plist").write_bytes(plistlib.dumps(info))
        with (
            patch("sys.argv", ["verify_archive.py", str(self.archive), *flags]),
            patch.object(verifier, "check_product",
                         side_effect=lambda bundle, *_: verifier.read_plist(bundle / "Info.plist")),
            patch.object(verifier, "check_symbols"),
            patch.object(verifier, "check_signing"),
            redirect_stdout(io.StringIO()),
        ):
            verifier.main()

    def test_release_accepts_exact_strings_and_explicit_false(self):
        self.verify(*self.release_args)

    def test_release_rejects_version_or_build_drift_on_each_plist(self):
        for label, info in (("app", self.app_info), ("extension", self.extension_info),
                            ("archive metadata", self.archive_info)):
            for key, wrong in (("CFBundleShortVersionString", "1.0"), ("CFBundleVersion", "02"),
                               ("CFBundleVersion", 2)):
                with self.subTest(label=label, key=key, wrong=wrong), patch.dict(info, {key: wrong}):
                    with self.assertRaisesRegex(SystemExit, f"{label} {key}"):
                        self.verify(*self.release_args)

    def test_release_rejects_missing_encryption_declaration_in_each_product(self):
        key = "ITSAppUsesNonExemptEncryption"
        for label, info in (("app", self.app_info), ("extension", self.extension_info)):
            with self.subTest(label=label), patch.dict(info):
                del info[key]
                with self.assertRaisesRegex(SystemExit, f"{label} {key}"):
                    self.verify(*self.release_args)

    def test_release_rejects_encryption_values_other_than_boolean_false(self):
        key = "ITSAppUsesNonExemptEncryption"
        for label, info in (("app", self.app_info), ("extension", self.extension_info)):
            for wrong in (True, 0, "false"):
                with self.subTest(label=label, wrong=wrong), patch.dict(info, {key: wrong}):
                    with self.assertRaisesRegex(SystemExit, f"{label} {key}"):
                        self.verify(*self.release_args)

    def test_release_requires_both_flags(self):
        for flags in (("--version", "1.0.0"), ("--build", "2")):
            errors = io.StringIO()
            with self.subTest(flags=flags), redirect_stderr(errors):
                with self.assertRaisesRegex(SystemExit, "^2$"):
                    self.verify(*flags)
                self.assertIn("--version and --build must be passed together", errors.getvalue())

    def test_release_rejects_even_an_exact_placeholder_version(self):
        for info in (self.app_info, self.extension_info, self.archive_info):
            info["CFBundleShortVersionString"] = "0.0.0"
        errors = io.StringIO()
        with redirect_stderr(errors), self.assertRaisesRegex(SystemExit, "^2$"):
            self.verify("--version", "0.0.0", "--build", "2")
        self.assertIn("0.0.0 placeholder", errors.getvalue())

    def test_legacy_archive_still_accepts_matching_placeholders_without_declarations(self):
        for info in (self.app_info, self.extension_info):
            info["CFBundleShortVersionString"] = "0.0.0"
            info["CFBundleVersion"] = "1"
            del info["ITSAppUsesNonExemptEncryption"]
        del self.archive_info["CFBundleShortVersionString"]
        del self.archive_info["CFBundleVersion"]
        self.verify()


if __name__ == "__main__":
    unittest.main()
