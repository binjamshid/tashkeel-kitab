"""Prepare independent offline annotation packets and reconcile two complete reviews."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

from quality_data import (EVALUATED, LINEAGE, MIN_SENTENCES, SPLITS, audit, decode, digest, indexed,
                          label, require, run)
from quality_score import WORD, clusters, reviewed_readings, witness_scores

FIELDS = {"construction", "oov", "mandatory", "unresolved", "suffix", "readings", "witness"}


def canonical(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":"))


def fingerprint(value):
    return sha256(canonical(value).encode("utf-8")).hexdigest()


def prepare(records):
    """Keep provenance, split labels, reviewer IDs and training material off the review screen."""
    sentences = []
    locations = {}
    for row in records.values():
        require(row["split"] in SPLITS, "unknown split")
        if row["split"] not in EVALUATED:
            continue
        for key in (*LINEAGE, "license"):
            label(row[key])
        require(row["register"] in MIN_SENTENCES, "unknown register")
        require("reviewers" not in row and "adjudication" not in row, "source already has review fields")
        sentence = dict(text=row["text"], words=[])
        for n, match in enumerate(WORD.finditer(row["text"])):
            clusters(match[0])
            opaque = f"s{len(sentences)+1}.w{n+1}"
            location = dict(id=opaque, span=list(match.span()))
            sentence["words"].append(location)
            locations[opaque] = location | {"sentence": row["id"]}
        require(sentence["words"], "missing supported tokens")
        sentences.append(sentence)
    require(sentences, "no review sentences")
    body = dict(schema=1, stage="review", sentences=sentences, corpus=fingerprint(list(records.values())))
    return body | {"packet": fingerprint(body)}, locations


def checked_response(result, packet, records, locations, expected):
    require(isinstance(result, dict) and
            set(result) == {"schema", "stage", "packet", "reviewer", "answers"} and
            type(result["schema"]) is int and result["schema"] == 1 and result["stage"] == packet["stage"]
            and result["packet"] == packet["packet"], "wrong review packet")
    identity = label(result["reviewer"])
    rows = result["answers"]
    require(isinstance(rows, dict) and rows.keys() == set(expected), "missing or extra occurrences")
    seen = set()
    for key, row in rows.items():
        require(isinstance(row, dict) and set(row) == FIELDS, "missing or extra annotation fields")
        label(row["construction"])
        where = locations[key]
        text = records[where["sentence"]]["text"]
        start, end = where["span"]
        reviewed_readings(row, clusters(text[start:end]))
        witness = row["witness"]
        witness_scores(witness, None)
        if witness and "span" in witness:
            left, right = witness["span"]
            require(left <= start < end <= right <= len(text), "witness outside source")
            point = (where["sentence"], left, right, witness["source"], witness["locator"], witness["argument"])
            require(point not in seen, "duplicate witness target")
            seen.add(point)
    return identity, rows


def reconcile(records, first, second):
    packet, locations = prepare(records)
    a, left = checked_response(first, packet, records, locations, locations)
    b, right = checked_response(second, packet, records, locations, locations)
    require(a != b, "two different reviewer IDs required")
    differences = {key: [left[key], right[key]] for key in locations if left[key] != right[key]}
    # Include the complete sentence and neighboring occurrence IDs so that
    # head references can be checked. Never preselect either disputed answer.
    body = dict(schema=1, stage="resolve", corpus=packet["corpus"], sentences=packet["sentences"],
                reviews=[fingerprint(first), fingerprint(second)], differences=differences)
    return body | {"packet": fingerprint(body)}, locations


def finalize(records, first, second, decision):
    packet, locations = reconcile(records, first, second)
    adjudication, decisions = checked_response(decision, packet, records, locations, packet["differences"])
    reviewers = [first["reviewer"], second["reviewer"]]
    gold = {key: where | decisions.get(key, first["answers"][key]) for key, where in locations.items()}
    # Two independently valid sets may select the same witness on different
    # words. The reconciled result must also have one anchor per source locus.
    answers = {k: {field: v[field] for field in FIELDS} for k, v in gold.items()}
    checked_response(decision | {"answers": answers}, packet, records, locations, locations)
    corpus = {k: (row | dict(reviewers=reviewers, adjudication=adjudication)
                  if row["split"] in EVALUATED else row) for k, row in records.items()}
    return corpus, gold, dict(occurrences=len(gold), disagreements=len(decisions), reviews=packet["reviews"],
                              decision=fingerprint(decision), packet=packet["packet"])


def read(path):
    return decode(path.read_text(encoding="utf-8"))


def write_new(path, contents):
    with path.open("x", encoding="utf-8") as f:
        path.chmod(0o600)
        f.write(contents)


def main():
    cli = ArgumentParser(description=__doc__)
    modes = cli.add_subparsers(dest="operation", required=True)
    for op in ("prepare", "compare", "finish"):
        p = modes.add_parser(op)
        p.add_argument("corpus", type=Path)
        if op != "prepare":
            p.add_argument("first", type=Path)
            p.add_argument("second", type=Path)
        if op == "finish":
            p.add_argument("decision", type=Path)
        p.add_argument("--out", type=Path, required=True)
    args = cli.parse_args()
    records = indexed(args.corpus)
    require(not args.out.exists() and not args.out.is_symlink(), "choose a fresh output path")
    if args.operation == "prepare":
        packet, locations = prepare(records)
    else:
        a, b = read(args.first), read(args.second)
        if args.operation == "compare":
            packet, locations = reconcile(records, a, b)
        else:
            corpus, gold, info = finalize(records, a, b, read(args.decision))
            report = audit(corpus)
            with TemporaryDirectory(dir=args.out.parent) as temp:
                folder = Path(temp)/"validated"
                folder.mkdir(mode=0o700)
                for name, rows in (("corpus", corpus), ("gold", gold)):
                    path = folder/(name+".jsonl")
                    write_new(path, "".join(canonical(v)+"\n" for v in rows.values()))
                    info[name+"_sha256"] = digest(path)
                write_new(folder/"review.json", canonical(info | {"audit": report})+"\n")
                require(not args.out.exists(), "occupied output directory")
                folder.rename(args.out)
            return info | {"failures": report["failures"]}
    write_new(args.out, canonical(packet)+"\n")
    return dict(packet=packet["packet"], occurrences=len(locations),
                disagreements=len(packet.get("differences", {})), failures=[])


if __name__ == "__main__":
    sys.exit(run(main))
