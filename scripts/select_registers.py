"""Choose among same-lineage TKBIDI01 exports on independent register scores."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import re
from pathlib import Path

import numpy as np

from check_sentence import BYTE_COUNT
from quality_data import decode, digest, require


def average(blobs, weights):
    require(len(blobs) == len(weights) and blobs and
            all(type(w) is int and 0 < w < 100 for w in weights), "invalid blend")
    total = np.zeros((BYTE_COUNT-8)//2, dtype=np.float32)
    for raw, weight in zip(blobs, weights, strict=True):
        require(len(raw) == BYTE_COUNT and raw.startswith(b"TKBIDI01"), "wrong editor layout")
        array = np.frombuffer(raw, "<f2", offset=8).astype(np.float32)
        require(np.isfinite(array).all(), "nonfinite editor checkpoint")
        total += array * weight
    result = (total / sum(weights)).astype("<f2")
    require(np.isfinite(result).all(), "invalid blended parameters")
    result[result == 0] = 0
    return b"TKBIDI01" + result.tobytes()


def dominates(candidate, baseline):
    require(set(candidate) == set(baseline) == {"classical", "modern"}, "both registers required")
    passed = True
    for register, previous in baseline.items():
        current = candidate[register]
        require(all(current[k] == previous[k] > 0 for k in ("words", "letters")), "changed validation budget")
        for row in (previous, current):
            for key in ("words","letters","wrong","ending_errors","excess_kasra","correct_kasra"):
                require(type(row[key]) is int and 0 <= row[key] <= row["letters" if key in ("letters","wrong") else "words"],
                        "invalid validation counts")
            require(row["correct_kasra"] + row["excess_kasra"] <= row["words"], "invalid kasra counts")
        passed &= (current["wrong"] < previous["wrong"] and current["ending_errors"] < previous["ending_errors"]
                   and current["correct_kasra"] >= previous["correct_kasra"]
                   and current["excess_kasra"] <= previous["excess_kasra"])
    return bool(passed)


def score(replay):
    return sum(r["wrong"]/r["letters"] + r["ending_errors"]/r["words"] for r in replay.values())


def inputs(original, continuation, validation, reserved):
    earlier = decode((original/"config.json").read_text())
    start = decode((original/"selected.json").read_text())
    new = decode((continuation/"config.json").read_text())
    require(new["initial_sha256"] == start["sha256"], "wrong initialization")
    for key in ("train_sha256", "validation_sha256", "secondary"):
        require(new[key] == earlier[key], "incompatible source identities")
    require(digest(validation) == new["validation_sha256"] and
            digest(reserved) == new["secondary"]["held_sha256"], "unexpected validation source")
    history = decode((continuation/"epochs.json").read_text())
    require([s["epoch"] for s in history] == list(range(1, new["epochs"]+1)), "partial fit")

    def read(root, row):
        path = root / f"epoch-{row['epoch']}.bin"
        require(path.stat().st_size == BYTE_COUNT, "invalid export length")
        raw = path.read_bytes()
        require(sha256(raw).hexdigest() == row["sha256"] and raw[:8] == b"TKBIDI01", "changed export")
        return raw

    seed = read(original,start)
    yield "previous",seed
    recent = []
    for row in history:
        if "sha256" not in row:
            continue
        raw = read(continuation,row)
        recent.append(raw)
        yield f"continued-{row['epoch']}",raw
    require(len(recent) >= 3, "fewer than three saved improvements")
    yield "earlier-pair", average(recent[-3:-1], [1, 1])
    yield "last-pair", average(recent[-2:], [1, 1])
    last = average(recent[-3:], [1]*3)
    yield "mean-last-three",last
    for n in (1,2,3):
        yield f"previous-{n}-quarters",average([seed,last], [n,4-n])


def verify_runtime(replay, classical, modern):
    """Reject a raw model win if the native editor loses on either register."""
    old, new = replay["comparisons"][0], replay["selected"]
    require(replay["schema"] == 1 and old["name"] == "previous" and
            new in replay["comparisons"][1:] and new["eligible"] is True and
            new["sha256"] != old["sha256"], "no eligible replacement")
    for split in ("metrics", "overlap"):
        require(dominates(new[split], old[split]), "raw evaluation regression")
    require(replay["validation_sha256"] != replay["reserved_sha256"], "duplicate validation source")
    previous, candidate = {}, {}
    for name, record, source in (("classical", classical, replay["validation_sha256"]),
                                 ("modern", modern, replay["reserved_sha256"])):
        identity = record["sha256"]
        keys = {"prior_sentence", "sentence", "corpus", "reference", "font", "probe", "scorer"}
        require(record["mode"] == "editor" and set(identity) in (keys, keys | {"syntax"}) and
                all(re.fullmatch("[0-9a-f]{64}", v) for v in identity.values()) and
                identity == classical["sha256"] | {"corpus": source} and identity["reference"] == identity["font"]
                and identity["prior_sentence"] == old["sha256"] and identity["sentence"] == new["sha256"],
                "native identity mismatch")
        expected = new["overlap"][name]
        words, letters = expected["words"], expected["letters"]
        for group, system in ((previous, "baseline"), (candidate, "candidate")):
            result = record[system]
            n, d = result["numerator"], result["denominator"]
            require(result["rows"] == words and all(
                d[k] == (letters if k == "der" else words) and type(n[k]) is int and 0 <= n[k] <= d[k]
                for k in ("last", "wer", "der", "correct_kasra", "excess_kasra")), "native budget mismatch")
            group[name] = dict(words=words, letters=letters, wrong=n["der"], ending_errors=words-n["last"],
                               correct_kasra=n["correct_kasra"], excess_kasra=n["excess_kasra"])
        changes = record["ending_changes"]
        require(set(changes) <= {"both_correct", "both_incorrect", "recovered", "lost"} and
                all(type(v) is int and v >= 0 for v in changes.values()) and sum(changes.values()) == words and
                changes.get("both_correct", 0) + changes.get("recovered", 0) == record["candidate"]["numerator"]["last"]
                and changes.get("both_correct", 0) + changes.get("lost", 0) == record["baseline"]["numerator"]["last"],
                "inconsistent paired results")
        require(record["candidate"]["numerator"]["wer"] <= record["baseline"]["numerator"]["wer"],
                "native word regression")
    require(dominates(candidate, previous), "native letter, ending or kasra regression")
    return new["sha256"]


def confirm(argv):
    cli = ArgumentParser(description="Confirm a selected editor fit on both native validation replays.")
    cli.add_argument("replay", type=Path)
    cli.add_argument("classical", type=Path)
    cli.add_argument("modern", type=Path)
    args = cli.parse_args(argv)
    print(verify_runtime(*(decode(p.read_text(encoding="utf-8"))
                           for p in (args.replay, args.classical, args.modern))))


def main():
    import torch
    from train_sentence import SentenceModel, restore, evaluate
    from sentence_data import arrays, inference_arrays

    cli = ArgumentParser(description=__doc__)
    for flag in ("original","continuation","validation","reserved","out"):
        cli.add_argument("--"+flag, type=Path, required=True)
    cli.add_argument("--device", choices=("cpu","mps"), default="cpu")
    args = cli.parse_args()
    torch.set_num_threads(2)
    if args.device == "cpu":
        torch.backends.mkldnn.enabled = False
    args.out.mkdir(parents=True, exist_ok=False)
    sources = {"classical": args.validation, "modern": args.reserved}
    pinned = {k: digest(v) for k, v in sources.items()}
    samples = {name: arrays(source, train=False)[0] for name, source in sources.items()}
    windows = {name: inference_arrays(source) for name, source in sources.items()}
    results = []
    winner, chosen = None, None
    for name, raw in inputs(args.original, args.continuation, args.validation, args.reserved):
        identity = sha256(raw).hexdigest()
        model = SentenceModel()
        restore(model,raw,identity)
        model = model.to(args.device)
        rates = {k: evaluate(model, v, args.device, 12288) for k, v in samples.items()}
        runtime = {k: evaluate(model, v, args.device, 12288, owned=mask) for k, (v, mask) in windows.items()}
        require(all(runtime[r][k] == rates[r][k] for r in sources for k in ("letters", "words")),
                "changed window budget")
        if name == "previous":
            reference, previous = rates, runtime
        better = dominates(rates, reference) and dominates(runtime, previous)
        row = dict(name=name, sha256=identity, metrics=rates, overlap=runtime, eligible=better,
                   score=score(rates) + score(runtime))
        results.append(row)
        if winner is None or (better and row["score"] < winner["score"]):
            winner, chosen = row, raw
        print(name, better, round(row["score"],7), [tuple(r[k] for k in
              ("wrong","ending_errors","correct_kasra","excess_kasra")) for r in runtime.values()], flush=True)
    require(chosen is not None and sha256(chosen).hexdigest() == winner["sha256"], "no valid model")
    require(pinned == {k: digest(v) for k, v in sources.items()}, "validation changed during selection")
    (args.out/"ArabicSentence.bin").write_bytes(chosen)
    records = dict(schema=1, selected=winner, comparisons=results, device=args.device,
                   validation_sha256=digest(args.validation), reserved_sha256=digest(args.reserved),
                   torch=str(torch.__version__), numpy=np.__version__)
    (args.out/"replay.json").write_text(json.dumps(records,indent=2,allow_nan=False))
    print("Selected",winner["name"],winner["sha256"])


if __name__ == "__main__":
    import sys
    if sys.argv[1:2] == ["confirm"]:
        confirm(sys.argv[2:])
    else:
        main()
