"""Validate an offline register, local evidence files and reproducible scoring inputs."""

import argparse
import csv
from datetime import datetime, timezone
import math
from pathlib import Path
import re
import sys

from quality_data import decode, digest, indexed, require, run
from quality_score import SURFACES, score

REGISTER = Path(__file__).resolve().parents[1] / "docs/qa/offline/gates.tsv"
SCENARIOS = {
    "DATA": "rights lineage independent_review adjudication contamination exclusions",
    "END": "carrier final suffix genitive kasra null pause tanwin minimal_pairs",
    "MOR": "clitics dual plurals weak five_nouns five_verbs deletion substitute_sign",
    "RULE": "active passive governor cause agreement coordination ellipsis rationale",
    "MODE": "direct literal full internal endings completion review pause connected",
    "AMB": "ranked unresolved conflict calibration unknown",
    "TEXT": "scalar_identity offsets repeated chunk_seams long_sentence cancellation idempotence",
    "QUR": "ttf woff2 editor keyboard headings partial conflicting_edition mixed_context",
    "WIT-H": "attested chain recension commentary unsupported",
    "POET": "hemistich meter rhyme exception prose_contrast",
    "WIT-G": "passage_to_rule rule_to_example variants wrong_page invented",
    "WIT-X": "missing corrupt stale out_of_pack refusal",
    "FONT": "ttf otf woff woff2 ttc otc glyf cff cff2 variable regular bold unseen user_selected fallback rejected",
    "RECOVERY": "cancel permissions interrupted low_disk failed_second_write originals collision",
    "LAYOUT": "harfbuzz core_text directwrite browser pdf geometry extraction",
    "OFF": "iphone ipad desktop disconnected blocked_egress reboot upgrade privacy damaged",
    "APP": "selection alternatives review undo evidence copy cancel",
    "KEY": "phone ipad floating restricted_host no_full_access return context stress memory",
    "UX": "arabic english rtl ltr mixed dynamic_type voiceover keyboard_navigation reduced_motion",
    "PERF": "cold warm memory energy stalls pressure startup disk",
    "REPRO": "manifest licenses rollback vowel carrier subject verse index occurrence mock_parser lookup asset",
}
MINIMUMS = {gate: dict.fromkeys(names.split(), 1) for gate, names in SCENARIOS.items()}
MINIMUMS["QUR"].update(ttf=6236, woff2=6236, editor=6236)
MINIMUMS["PERF"].update(cold=30, warm=1000)


def local(root, name):
    require(isinstance(name, str) and name and not Path(name).is_absolute(), "relative path required")
    root = root.resolve(strict=True)
    path = (root / name).resolve(strict=True)
    require(path.is_relative_to(root) and path.is_file() and path.stat().st_size, "bad evidence path")
    return path


def checked_file(root, descriptor):
    path = local(root, descriptor["path"])
    require(digest(path) == descriptor["sha256"], "file digest mismatch")
    return path


def performance(targets):
    require(isinstance(targets, list) and targets, "missing performance samples")
    surfaces = set()
    for target in targets:
        surface = target["surface"]
        surfaces.add(surface)
        require(target["target"].strip(), "missing device identifier")
        for key in ("cold_ms", "warm_ms"):
            samples = target[key]
            require(isinstance(samples, list) and len(samples) >= (30 if key == "cold_ms" else 1000),
                    "sparse timing samples")
            require(all(type(t) in (int, float) and math.isfinite(t) and t > 0 for t in samples),
                    "invalid latency")
        warm = target["warm_ms"]
        if surface == "font":
            prior = target["baseline_ms"]
            require(len(prior) == len(warm) and all(type(t) in (int, float) and math.isfinite(t)
                    and t > 0 for t in prior), "unpaired font latencies")
            limit = 1.25 * sorted(prior)[math.ceil(.95 * len(prior)) - 1]
        else:
            limit = 50 if surface == "keyboard" else 1000
            if surface == "editor":
                require(target["words"] == 250, "wrong editor workload")
        require(sorted(warm)[math.ceil(.95 * len(warm)) - 1] <= limit, "warm p95 missed")
    require(surfaces == set(SURFACES), "missing or unknown performance surface")


def replay(root, inputs):
    checked = set()
    corpus, gold, critical = (checked_file(root, inputs[k]) for k in ("corpus", "gold", "critical"))
    records = indexed(corpus)
    answers = indexed(gold)
    requirements = decode(critical.read_text(encoding="utf-8"))
    for pair in inputs["pairs"]:
        surface = pair["surface"]
        current = checked_file(root, pair["candidate"])
        prior = checked_file(root, pair["baseline"])
        require(not current.samefile(prior), "baseline reused as candidate")
        report = score(records, answers, indexed(current), indexed(prior), requirements, surface, pair["context"])
        require(not report["failures"], "quality floors or independence failed")
        checked.add(surface)
    require(checked == set(SURFACES), "missing score surface")


def validate_row(row, root, commit):
    gate = row["gate"]
    require(row["state"] == "passed", "gate still open")
    require(all(isinstance(v, str) and v.strip() and v.strip().lower() not in
                {"-", "pending", "unknown", "todo", "tbd", "n/a", "skipped"} for v in row.values()),
            "incomplete evidence fields")
    require(row["commit"] == commit, "wrong revision")
    utc = datetime.strptime(row["utc"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    require(utc <= datetime.now(timezone.utc), "future evidence")
    name, sha = row["evidence"].rsplit("#", 1)
    receipt = decode(checked_file(root, dict(path=name, sha256=sha)).read_text(encoding="utf-8"))
    require(receipt["schema"] == 1 and receipt["gate"] == gate and receipt["commit"] == commit,
            "receipt mismatch")
    artifact = checked_file(root, dict(path=receipt["artifact"], sha256=row["artifact_sha256"]))
    fixture = checked_file(root, dict(path=receipt["fixture"], sha256=row["fixture_digest"]))
    proof = checked_file(root, receipt["proof"])
    require(len({artifact, fixture, proof}) == 3, "distinct artifact, fixture and proof required")
    cases = receipt["cases"]
    require(isinstance(cases, dict) and MINIMUMS[gate].keys() <= cases.keys(), "missing scenario")
    total = 0
    for scenario, result in cases.items():
        require(set(result) == {"expected", "actual", "passed"} and
                all(type(n) is int for n in result.values()), "invalid case counts")
        n = result["expected"]
        require(n >= MINIMUMS[gate].get(scenario, 1) and n == result["actual"] == result["passed"],
                "failed, skipped or sparse scenario")
        total += n
    require(row["expected_actual_count"] == f"{total}/{total}/{total}", "count mismatch")
    if gate == "DATA":
        replay(root, receipt["inputs"])
    if gate == "QUR":
        from train_context import verse_rows
        verse_rows(fixture)  # pinned numbered-text checksum, 6,236 references and 77,800 words
        require(all(cases[k]["passed"] == 6236 for k in ("ttf", "woff2", "editor")),
                "expected each numbered verse exactly once")
    if gate == "PERF":
        performance(decode(proof.read_text(encoding="utf-8")))


def register(path):
    with path.open(encoding="utf-8", newline="") as stream:
        reader = csv.DictReader(stream, delimiter="\t", strict=True)
        items = list(reader)
        require(len(items) == len(SCENARIOS) and {r["gate"] for r in items} == SCENARIOS.keys(),
                "expected all 21 distinct gates")
        return reader.fieldnames, {row["gate"]: row for row in items}


def validate(path, commit):
    require(re.fullmatch("[a-f0-9]{40}", commit) and commit != "0" * 40, "expected full candidate SHA")
    fields, template = register(REGISTER)
    headers, rows = register(path)
    require(headers == fields, "gate register columns changed")
    failures = []
    for gate, row in rows.items():
        require(row["required_evidence"] == template[gate]["required_evidence"] and None not in row,
                "gate requirement changed")
        require(row["state"] in {"pending", "failed", "blocked", "passed"}, "invalid gate state")
        if row["state"] != "passed":
            failures.append(gate + ":" + row["state"])
            continue
        try:
            validate_row(row, path.resolve().parent, commit)
        except (KeyError, TypeError, OSError, ValueError, AttributeError, IndexError, OverflowError) as error:
            reason = str(error) if type(error) is ValueError else type(error).__name__
            failures.append(gate + ":" + reason)
    return dict(schema=1, commit=commit, gates=len(rows), failures=failures)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("register", type=Path)
    parser.add_argument("--commit", required=True)
    args = parser.parse_args()
    return validate(args.register, args.commit)


if __name__ == "__main__":
    sys.exit(run(main))
