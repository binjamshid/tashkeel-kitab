"""Ensure that an unavailable local control cannot count as blocked egress."""
import errno
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch

from offline_host import check_denial, run_guarded


class OfflineChecks(unittest.TestCase):
    def test_permission_denial_is_distinct_from_an_unreachable_endpoint(self):
        check_denial(0, errno.EPERM)
        check_denial(0, errno.EACCES)
        for before, after in ((errno.EPERM, errno.EPERM), (0, 0), (0, errno.ECONNREFUSED),
                              (0, errno.ENETUNREACH), (0, errno.ECONNRESET)):
            with self.assertRaises(ValueError):
                check_denial(before, after)

    def test_both_controls_precede_a_single_guarded_run(self):
        with patch("offline_host.probe") as probe, patch("offline_host.subprocess.run") as run:
            run_guarded(Path("kit"))
            self.assertEqual(probe.call_count, 2)
            run.assert_called_once()
            cmd = list(map(str, run.call_args.args[0]))
            self.assertEqual(cmd[:5], ["/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny network*)",
                                      sys.executable, "-B"])
            self.assertEqual(cmd[-3:], ["--swift", "--stage", "kit"])
            self.assertTrue(run.call_args.kwargs["check"])
        with patch("offline_host.probe", side_effect=[None, ValueError("no denial")]), \
                patch("offline_host.subprocess.run") as run:
            with self.assertRaisesRegex(ValueError, "no denial"):
                run_guarded(None)
            run.assert_not_called()
        with patch("offline_host.probe"), patch("offline_host.subprocess.run",
                                               side_effect=subprocess.CalledProcessError(1, "host")):
            with self.assertRaises(subprocess.CalledProcessError):
                run_guarded(None)
