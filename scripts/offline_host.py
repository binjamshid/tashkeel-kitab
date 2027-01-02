"""Rehearse the Mac language tests with networking denied to the process tree."""
from argparse import ArgumentParser
import errno
from pathlib import Path
import socket
import subprocess
import sys

from quality_data import require


GUARD = ("/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny network*)")
CLIENT = """
import socket, sys
with socket.socket(int(sys.argv[1]), socket.SOCK_STREAM) as sock:
    sock.settimeout(3)
    print(sock.connect_ex((sys.argv[2], int(sys.argv[3]))))
"""


def check_denial(before, after):
    require(before == 0, "positive loopback control failed")
    require(after in {errno.EPERM, errno.EACCES}, "network denial was not demonstrated")


def probe(family, address):
    # Never contact the internet, a service on the Mac, or a fixed port.
    with socket.socket(family, socket.SOCK_STREAM) as listener:
        listener.bind((address, 0))
        listener.listen(2)
        command = [sys.executable, "-B", "-c", CLIENT, str(int(family)), address,
                   str(listener.getsockname()[1])]
        before = int(subprocess.check_output(command, timeout=15))
        after = int(subprocess.check_output([*GUARD, *command], timeout=15))
        check_denial(before, after)
        print(f"{family.name} loopback control succeeded, sandbox denied connection with errno {after}",
              flush=True)


def run_guarded(stage):
    probe(socket.AF_INET, "127.0.0.1")
    probe(socket.AF_INET6, "::1")
    command = [*GUARD, sys.executable, "-B", "-u", Path(__file__).with_name("quality_ci.py"), "--swift"]
    if stage:
        command.extend(["--stage", stage])
    subprocess.run(command, check=True)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--stage", type=Path, help="Optional matching Apple development build")
    run_guarded(parser.parse_args().stage)
