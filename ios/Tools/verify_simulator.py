"""Run and inventory an existing simulator. Never creates, erases or configures a device."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

from verify_offline import check_app

IOS = Path(__file__).resolve().parents[1]
TEST = re.compile(r"^\s*(?:@MainActor\s+)?func\s+(test\w+)\s*\(\s*\)", re.M)
PERF = "OfflinePerformanceTests"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def existing_device(snapshot, name, version):
    require(name.startswith(("iPhone ", "iPad ")), "Choose an existing iPhone or iPad simulator")
    runtime = "com.apple.CoreSimulator.SimRuntime.iOS-" + version.replace(".", "-")
    eligible = [d for d in snapshot["devices"].get(runtime, []) if d["name"] == name and d["isAvailable"]]
    require(len(eligible) == 1, "Missing or ambiguous simulator")
    return eligible[0]["udid"]


def inventory(ios, performance):
    suites, tests = [], set()
    for directory, bundle in (("Tests", "TashkeelTests"), ("UITests", "TashkeelUITests")):
        for path in sorted((ios / directory).glob("*Tests.swift")):
            if (path.stem == PERF) != performance:
                continue
            methods = TEST.findall(path.read_text(encoding="utf-8"))
            require(methods and len(methods) == len(set(methods)), "Empty or duplicate XCTest methods")
            suites.append(f"{bundle}/{path.stem}")
            tests.update(f"{path.stem}/{method}()" for method in methods)
    require(tests and (performance or any(s.startswith("TashkeelUITests/") for s in suites)),
            "Incomplete test inventory")
    return suites, tests


def validate(summary, report, device, name, version, expected):
    require(len(report["devices"]) == len(summary["devicesAndConfigurations"]) == 1, "Unexpected device count")
    for actual in (report["devices"][0], summary["devicesAndConfigurations"][0]["device"]):
        require(actual["deviceId"] == device and actual["deviceName"] == name and
                actual["platform"] == "iOS Simulator" and actual["osVersion"] == version, "Wrong test device")
    require(summary["result"] == "Passed" and summary["totalTestCount"] == summary["passedTests"] ==
            len(expected) > 0 and not any(summary[k] for k in
            ("failedTests", "skippedTests", "expectedFailures", "testFailures")), "Failed, missing or skipped tests")
    seen = Counter()

    def visit(node):
        if node["nodeType"] == "Test Case":
            require(node["result"] == "Passed", "Non-passing case")
            seen[node["nodeIdentifier"]] += 1
        for child in node.get("children", []):
            visit(child)

    for root in report["testNodes"]:
        visit(root)
    require(seen == Counter(expected), "Test identifiers differ or a test was repeated")
    return sorted(seen)


def load_timings(directory):
    entries = json.loads((directory/"manifest.json").read_text())
    reports = {}
    for group in entries:
        for attachment in group["attachments"]:
            if not attachment["suggestedHumanReadableName"].startswith("Timing-"):
                continue
            path = (directory/attachment["exportedFileName"]).resolve(strict=True)
            require(path.parent == directory.resolve(), "Outside attachment")
            stats = json.loads(path.read_bytes())
            name = stats["surface"]
            require(name in {"keyboard", "editor"} and name not in reports, "Unexpected timing attachment")
            require(len(stats["cold_ms"]) == 30 and len(stats["warm_ms"]) == 1000 and
                    stats["words"] == (3 if name == "keyboard" else 250), "Wrong measurement budget")
            samples = stats["cold_ms"] + stats["warm_ms"]
            require(all(type(s) in (int, float) and 0 < s < float("inf") for s in samples), "Invalid sample")
            p95 = sorted(stats["warm_ms"])[949]
            require(p95 == stats["p95_ms"] and p95 <= (50 if name == "keyboard" else 1000), "Warm p95 missed")
            require([m["after_warm"] for m in stats["memory"]] == list(range(0, 1001, 100)), "Missing memory sample")
            for m in [stats["initial_memory"], *stats["memory"]]:
                require(m["peak_resident_bytes"] >= m["resident_bytes"] > 0 and m["footprint_bytes"] > 0,
                        "Missing footprint")
            reports[name] = stats
    require(len(reports) == 2, "Both timed providers are required")
    return reports


def xc(*args):
    return json.loads(subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", *args]))


def tree_digest(root):
    # Ignore Xcode's per-user UI state, never a project, fixture or provider asset.
    result = sha256()
    excluded = {"xcuserdata", "__pycache__", ".DS_Store", "DerivedData", ".git"}
    for f in sorted(root.rglob("*")):
        relative = f.relative_to(root)
        if excluded.intersection(relative.parts) or not f.is_file():
            continue
        result.update(relative.as_posix().encode() + b"\0")
        result.update(sha256(f.read_bytes()).digest())
    return result.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", required=True)
    parser.add_argument("--os", required=True)
    parser.add_argument("--suite", required=True, choices=["functional", "performance"])
    parser.add_argument("--derived", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    performance = args.suite == "performance"
    config = "Release" if performance else "Debug"
    suites, expected = inventory(IOS, performance)
    find = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"])
    device = existing_device(json.loads(find), args.name, args.os)
    out, dd = args.out.resolve(), args.derived.resolve()
    require(not out.is_relative_to(IOS) and not dd.is_relative_to(IOS), "Choose output paths outside ios")
    out.mkdir(mode=0o700, parents=True, exist_ok=False)
    run = out/"Test.xcresult"
    initial = tree_digest(IOS)
    print(f"{args.name} iOS {args.os} • {config} • {len(expected)} required tests", flush=True)
    command = ["xcodebuild", "-project", str(IOS/"Tashkeel.xcodeproj"), "-scheme", "Tashkeel",
               "-configuration", config, "-sdk", "iphonesimulator", "-destination", "id="+device,
               "-destination-timeout", "140", "-parallel-testing-enabled", "NO", "-jobs", "3",
               "-derivedDataPath", str(dd), "-resultBundlePath", str(run),
               "-disableAutomaticPackageResolution", "-skipPackageUpdates", "COMPILER_INDEX_STORE_ENABLE=NO",
               "ONLY_ACTIVE_ARCH=YES", *["-only-testing:"+suite for suite in suites], "test"]
    with (out/"build.log").open("x") as log:
        subprocess.run(command, check=True, stdout=log, stderr=subprocess.STDOUT, cwd=IOS)
    require(initial == tree_digest(IOS), "Source changed during verification")
    app = dd/"Build/Products"/(config+"-iphonesimulator")/"Tashkeel.app"
    check_app(app)
    summary = xc("summary", "--path", run)
    report = xc("tests", "--path", run)
    passed = validate(summary, report, device, args.name, args.os, expected)
    result = dict(schema=1, device=args.name, os=args.os, os_build=report["devices"][0]["osBuildNumber"],
                  configuration=config, ios_sha256=initial, app_tree_sha256=tree_digest(app), passed=passed,
                  total=len(passed), skipped=0, failed=0, start=summary["startTime"], finish=summary["finishTime"],
                  runtime_warnings=summary["runtimeWarnings"])
    if performance:
        with TemporaryDirectory(dir=out) as temp:
            directory = Path(temp)/"timings"
            subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", run,
                            "--output-path", directory], check=True)
            result["timings"] = load_timings(directory)
    with (out/"verified.json").open("x") as target:
        json.dump(result, target, indent=2, sort_keys=True, allow_nan=False)
    print(f"Verified {len(passed)} exact cases, zero skipped", flush=True)


if __name__ == "__main__":
    main()
