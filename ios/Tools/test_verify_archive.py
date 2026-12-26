"""Regression checks for the device archive verifier, independent of signing credentials."""
import plistlib
import subprocess
import unittest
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


if __name__ == "__main__":
    unittest.main()
