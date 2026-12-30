"""Fit a bounded whole-word selector on local calibration splits only."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess

import numpy as np
from sklearn.tree import DecisionTreeRegressor

from eval_font import load_eval_segments
from scorer import label
from filter_prose import windows, words, news_segments, read


def labels_for(row):
    labels = {}
    offset = 0
    for bare, marks in row:
        labels[offset] = [label(m) for m in marks]
        offset += len(bare)+1
    return labels


def losses(prediction, expected):
    if not prediction or any(not 0 <= c < 15 for c in prediction):
        raise ValueError("Invalid prediction")
    mismatch = sum(a != b for a, b in zip(prediction, expected, strict=True))
    return [mismatch, int(mismatch != 0), int(prediction[-1] != expected[-1]),
            int(prediction[-1] & 7 == 6 and expected[-1] & 7 != 6),
            int(prediction[-1] & 7 != 6 and expected[-1] & 7 == 6)]


def held_out(text):
    # Independent of the scorer's SHA-256 % 20 training reservation. Reusing
    # the same digest with % 5 would put every reserved row into one fold.
    key = b"reading-selection/v1\0" + text.encode()
    return int.from_bytes(sha256(key).digest()[:4], "little") % 5 == 0


def disjoint_rows(path, blocked):
    seen = set()
    for raw in read([path]):
        tokens = words(raw)
        if not tokens or tokens in blocked[0] or tokens in seen or any(g in blocked[1] for g in windows(tokens)):
            continue
        seen.add(tokens)
        yield raw


def collect(rows, trace):
    X, metrics, reserved = [], [], []
    for (text, row), line in zip(rows, trace, strict=True):
        expected = labels_for(row)
        seen = set()
        fold = held_out(text)
        for item in json.loads(line):
            offset, features = item["offset"], item["features"]
            if offset not in expected or offset in seen or len(features) != 33:
                raise ValueError("Selector trace misaligned")
            seen.add(offset)
            a, b = item["choices"]
            y = expected[offset]
            if len(a) != len(y) or len(b) != len(y):
                raise ValueError("Length mismatch")
            if a == b or features[18] and features[0] <= 6 and not features[15]:
                continue
            metrics.append([losses(a, y), losses(b, y)])
            X.append(features)
            reserved.append(fold)
    if not X:
        raise ValueError("No candidate disagreements")
    return np.asarray(X, np.int32), np.asarray(metrics, np.int32), np.asarray(reserved, bool)


def export(tree):
    nodes = []
    for i, f in enumerate(tree.feature):
        if f < 0:
            nodes.append([int(tree.value[i, 0, 0] >= 0)])
        else:
            nodes.append([int(f), int(np.floor(tree.threshold[i])),
                          int(tree.children_left[i]), int(tree.children_right[i])])
    if len(nodes) > 2047:
        raise ValueError("Too many decision nodes")
    return nodes


def fit(groups, digest):
    x, metrics, reserved = (np.concatenate(values) for values in zip(*groups, strict=True))
    if np.count_nonzero(reserved) < 100 or np.count_nonzero(~reserved) < 1000:
        raise ValueError("Calibration folds too small")
    # Reward whole-word accuracy and prioritize the final mark. Preserving
    # a correct kasra is scored separately from avoiding a spurious one.
    loss = metrics @ np.array([1., 2., 4., 1., 2.])
    tree = DecisionTreeRegressor(min_samples_leaf=80, max_depth=10, random_state=42)
    tree.fit(x[~reserved], (loss[:,0]-loss[:,1])[~reserved])
    diagnostics = []
    for features, measures, hold in groups:
        if not .1 <= hold.mean() <= .3:
            raise ValueError("Each source needs both fitting and held-out rows")
        votes = (tree.predict(features[hold]) >= 0).astype(np.int32)
        scores = measures[hold]
        picked = scores[np.arange(len(votes)), votes].sum(0)
        diagnostics.append(dict(holdout_disagreements=len(votes), local=scores[:,0].sum(0).tolist(),
                                sentence=scores[:,1].sum(0).tolist(), chosen=picked.tolist()))
    return dict(version=1, provider=digest, nodes=export(tree.tree_)), diagnostics


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--editor", type=Path, required=True)
    p.add_argument("--font", type=Path, required=True)
    p.add_argument("--scorer", type=Path, required=True)
    p.add_argument("--sentence", type=Path, required=True)
    p.add_argument("--calibration", type=Path, required=True, nargs="+")
    p.add_argument("--exclude", type=Path, nargs="+", required=True)
    p.add_argument("--news", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    args = p.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    digest = sha256(args.sentence.read_bytes()).hexdigest()
    cmd = [args.editor, args.font, args.scorer, args.sentence, digest, "--selection-data"]
    groups, hashes = [], set()
    held = {words(text) for file in args.exclude for text, _ in load_eval_segments(file)}
    held.update(words(text) for text in news_segments(read([args.news])))
    blocked = held, {g for row in held for g in windows(row)}
    if not blocked[1]:
        raise ValueError("No exclusion windows")
    for i, path in enumerate(args.calibration):
        identity = sha256(path.read_bytes()).hexdigest()
        if identity in hashes:
            raise ValueError("Duplicate calibration source")
        hashes.add(identity)
        from tempfile import TemporaryDirectory
        with TemporaryDirectory(dir=args.output) as tmp:
            clean = Path(tmp) / "clean.txt"
            with clean.open("x") as dest:
                dest.writelines(disjoint_rows(path, blocked))
            rows = load_eval_segments(clean)
        if not rows:
            raise ValueError("No calibration rows remain")
        proc = subprocess.run(cmd, input="".join(t+"\n" for t,_ in rows), text=True,
                              stdout=subprocess.PIPE, check=True)
        group = collect(rows, proc.stdout.splitlines())
        print(f"Split {i+1}: {len(rows)} rows and {len(group[0])} disagreements", flush=True)
        groups.append(group)
        np.savez_compressed(args.output/f"group-{i}.npz", x=group[0], metrics=group[1], reserved=group[2])
    policy, checks = fit(groups, digest)
    encoded = json.dumps(policy, separators=(",", ":")).encode()
    (args.output/"selector.json").write_bytes(encoded)
    report = dict(sources=sorted(hashes), sha256=sha256(encoded).hexdigest(), nodes=len(policy["nodes"]),
                  metrics=["wrong_letters", "wrong_words", "wrong_endings", "extra_kasra", "lost_kasra"],
                  comparisons=checks)
    (args.output/"report.json").write_text(json.dumps(report, indent=2))
    print(json.dumps(report))


if __name__ == "__main__":
    main()
