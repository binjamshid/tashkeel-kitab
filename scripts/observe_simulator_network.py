"""Sample byte counters from the two local Tashkeel processes. No packet contents."""
from argparse import ArgumentParser
from collections import Counter
import csv
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import socket
import subprocess
import sys

from quality_data import require


TARGETS = ("Tashkeel", "TashkeelKeyboard")
CONTROL_BYTES = 8192
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ios/Tools"))


def processes(snapshot, device):
    current = {}
    for row in snapshot.splitlines():
        record = row.strip().split(None, 1)
        if len(record) != 2:
            continue
        pid, command = record
        if f"/CoreSimulator/Devices/{device}/" not in command:
            continue
        name = Path(command).name
        if name in TARGETS and (command.endswith("/Tashkeel.app/Tashkeel") or
                                command.endswith("/TashkeelKeyboard.appex/TashkeelKeyboard")):
            require(pid.isdecimal() and name not in current.values(), "unknown or duplicate target")
            current[pid] = name
    return current


def counters(raw, control, monitored):
    samples = []
    for fields in csv.reader(raw.splitlines()):
        if fields == ["", "bytes_in", "bytes_out", ""]:
            samples.append({})
            continue
        require(len(fields) == 4 and samples and not fields[-1], "unexpected counter format")
        pid = fields[0].rsplit(".", 1)[-1]
        require(pid in monitored or pid == control, "unrelated counter")
        require(pid not in samples[-1] and fields[1].isdecimal() and fields[2].isdecimal(),
                "missing or duplicate byte count")
        samples[-1][pid] = (int(fields[1]), int(fields[2]))
    require(len(samples) == 2 and all(min(row.get(control, (0, 0))) >= CONTROL_BYTES for row in samples),
            "local traffic control was not observed")
    return samples


def read(device):
    listing = subprocess.check_output(["ps", "-Ao", "pid=,comm="], text=True)
    return processes(listing, device)


def observe(device, count):
    control = str(os.getpid())
    seen, rows, peak = Counter(), Counter(), Counter()
    begin = datetime.now(timezone.utc)
    with socket.socket() as listener, socket.socket() as client:
        listener.bind(("127.0.0.1", 0))
        listener.listen(1)
        client.connect(listener.getsockname())
        peer, _ = listener.accept()
        with peer:
            client.sendall(bytes(CONTROL_BYTES))
            require(len(peer.recv(CONTROL_BYTES, socket.MSG_WAITALL)) == CONTROL_BYTES, "loopback write failed")
            for _ in range(count):
                targets = read(device)
                command = ["nettop", "-n", "-P", "-L", "2", "-s", "1", "-J", "bytes_in,bytes_out", "-p", control]
                for pid in targets:
                    command.extend(["-p", pid])
                raw = subprocess.check_output(command, text=True, timeout=15)
                result = counters(raw, control, targets)
                still = read(device)
                for pid, name in targets.items():
                    for sample in result:
                        if pid in sample:
                            rows[name] += 1
                            peak[name] = max(peak[name], sum(sample[pid]))
                    if still.get(pid) == name:
                        seen[name] += 1
    require(all(seen[name] > 0 for name in TARGETS), "not all simulator processes were exercised")
    return dict(schema=1, start=begin.isoformat(), end=datetime.now(timezone.utc).isoformat(),
                control_samples=2 * count, control_bytes=CONTROL_BYTES,
                observations={name: dict(active_windows=seen[name], counter_rows=rows[name], max_bytes=peak[name])
                              for name in TARGETS},
                limits="Process snapshots only. Short-lived connections and system services can be missed.",
                passed=not any(peak.values()))


def main():
    from verify_simulator import existing_device
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--name", required=True)
    parser.add_argument("--os", required=True)
    parser.add_argument("--windows", type=int, default=60)
    args = parser.parse_args()
    require(1 <= args.windows <= 900, "expected 1 to 900 windows")
    devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    device = existing_device(devices, args.name, args.os)
    report = observe(device, args.windows)
    report.update(device=args.name, os=args.os)
    print(json.dumps(report, indent=2, allow_nan=False))
    raise SystemExit(0 if report["passed"] else 1)


if __name__ == "__main__":
    main()
