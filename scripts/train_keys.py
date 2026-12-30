"""Fit a compact Arabic keyboard model on complete prefix-only windows."""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory
from time import monotonic

import numpy as np
import torch
from torch import nn

from sentence_data import arrays, keyboard_index, keyboard_windows, reserved_rows
from train_sentence import SentenceModel, encode


def batches(records, indices, device, rng=None, samples=500_000):
    if rng is not None:
        indices = indices[rng.choice(len(indices), min(samples, len(indices)), replace=False)]
    length = indices[:, 3] - indices[:, 1]
    lower, pairs = 0, []
    for width in (16, 32, 64, 128):
        selected = indices[(length > lower) & (length <= width)]
        n = 8192 // width
        pairs.extend((selected[i:i+n], width) for i in range(0, len(selected), n))
        lower = width
    if rng is not None:
        rng.shuffle(pairs)
    for rows, width in pairs:
        x, active = keyboard_windows(records, rows, width)
        yield torch.from_numpy(x.astype(np.int32)).to(device), torch.from_numpy(active).to(device)


@torch.no_grad()
def evaluate(model, validation, index, device):
    model.eval()
    counts = np.zeros(6, dtype=np.int64)
    for data, active in batches(validation, index, device):
        y = data[..., 3]
        pred = model(data, torch.zeros_like(y)).argmax(-1).cpu().numpy()
        truth = y.cpu().numpy()
        mask = active.cpu().numpy()
        final = (data[..., 0].cpu().numpy() > 72) & mask
        errors = pred != truth
        counts += (mask.sum(), (mask & errors).sum(), final.sum(), (final & errors).sum(),
                   (final & (pred % 8 == 6) & (truth % 8 == 6)).sum(),
                   (final & (pred % 8 == 6) & (truth % 8 != 6)).sum())
    if counts[2] != len(index) or not counts[2]:
        raise ValueError("Pending word count mismatch")
    return list(map(int, counts))


def restore(model, raw, digest):
    """Load an authenticated predictor as an initialization without pickle."""
    expected = {b"TKKEYS01": 621_542, b"TKKEYS02": 1_671_206}
    if (not model.keyboard or sha256(raw).hexdigest() != digest or raw[:8] != model.magic
            or len(raw) != expected.get(model.magic)):
        raise ValueError("Invalid keyboard initialization")
    values = np.frombuffer(raw, dtype="<f2", offset=8).astype(np.float32)
    if not np.isfinite(values).all():
        raise ValueError("Invalid weights")
    cursor = 0
    def copy(tensor):
        nonlocal cursor
        end = cursor + tensor.numel()
        tensor.copy_(torch.from_numpy(values[cursor:end].reshape(tensor.shape)))
        cursor = end
    with torch.no_grad():
        for layer in (model.symbol, model.start, model.end, model.hint):
            copy(layer.weight)
        for k in range(model.encoder.num_layers):
            for suffix in (f"_l{k}", f"_l{k}_reverse"):
                for field in ("weight_ih", "weight_hh", "bias_ih"):
                    copy(getattr(model.encoder, field + suffix))
                getattr(model.encoder, "bias_hh" + suffix).zero_()
        copy(model.output.weight)
        copy(model.output.bias)
    if cursor != len(values) or encode(model) != raw:
        raise ValueError("Initialization round trip failed")


def train(data, validation, out, device, epochs, *, start_from=None, digest=None, wide=False,
          samples=500_000, lineage=None):
    if epochs <= 0 or samples <= 0:
        raise ValueError("Expected positive epochs and a positive sample count")
    if bool(start_from) != bool(digest):
        raise ValueError("Supply both initialization and digest")
    seed = 716 if start_from else 715
    torch.manual_seed(seed)
    torch.set_num_threads(3)
    rng = np.random.default_rng(seed)
    model = SentenceModel(keyboard=True, wide=wide)
    if start_from:
        restore(model, start_from.read_bytes(), digest)
    model = model.to(device)
    rate = .0016 if start_from else (.003 if wide else .004)
    (out/"config.json").write_text(json.dumps(dict(seed=seed, epochs=epochs, device=device, initial_sha256=digest,
                                                    torch=str(torch.__version__), learning_rate=rate,
                                                    layout=model.magic.decode(), samples=samples,
                                                    sources=lineage), indent=2))
    fit = keyboard_index(data)
    held = keyboard_index(validation)
    opt = torch.optim.AdamW(model.parameters(), lr=rate, weight_decay=.002)
    report = []
    best = math.inf
    for epoch in range(epochs):
        start = monotonic()
        model.train()
        for i, (x, active) in enumerate(batches(data, fit, device, rng, samples)):
            y = x[..., 3].long()
            # Sometimes preceding words already contain accepted marks.
            typed = (torch.rand(y.shape, device=device) < .08) | (
                ~active & (torch.rand((len(y), 1), device=device) < .2))
            hints = typed * y
            prediction = model(x, hints)
            loss = nn.functional.cross_entropy(prediction.transpose(1, 2), y, reduction="none")
            weight = active.float() * (1 + (x[..., 0] > 72).float()) * (hints == 0)
            total = (loss * weight).sum()/weight.sum().clamp(min=1)
            opt.zero_grad(set_to_none=True)
            total.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            opt.param_groups[0]["lr"] = rate*(.55+.45*math.cos(math.pi*epoch/epochs))
            opt.step()
            if not i % 500:
                print(epoch+1, i, round(total.item(), 4), round(monotonic()-start, 1), flush=True)
        letters, errors, words, endings, right, excess = evaluate(model, validation, held, device)
        score = errors/letters + endings/words
        row = dict(epoch=epoch+1, letters=letters, incorrect_letters=errors, words=words, ending_errors=endings,
                   correct_kasra=right, excess_kasra=excess, elapsed=monotonic()-start)
        if score < best:
            raw = encode(model)
            best = score
            row.update(bytes=len(raw), digest=sha256(raw).hexdigest())
            (out/f"epoch-{epoch+1}.bin").write_bytes(raw)
        report.append(row)
        (out/"report.json").write_text(json.dumps(report, indent=2))
        print(json.dumps(row), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("data", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--device", choices=["mps", "cpu"], default="cpu")
    parser.add_argument("--start-from", type=Path)
    parser.add_argument("--digest")
    parser.add_argument("--epochs", type=int, default=14)
    parser.add_argument("--wide", action="store_true", help="Fit the 112-state TKKEYS02 prefix layout")
    parser.add_argument("--samples", type=int, default=500_000, help="Maximum distinct windows per epoch")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    if args.samples < 1 or args.epochs < 1 or bool(args.start_from) != bool(args.digest):
        parser.error("Expected positive training budgets and paired initialization")
    names = ("context-train.txt", "fadel-clean.txt", "fadel-val.txt")

    def sources():
        return {name: sha256((args.data/name).read_bytes()).hexdigest() for name in names}

    initial = sources()
    records, _ = arrays(args.data/"context-train.txt", train=True)
    with TemporaryDirectory(dir=args.output) as scratch:
        file = Path(scratch)/"held.txt"
        reserved_rows(args.data/"context-train.txt", args.data/"fadel-clean.txt", file, 100_000)
        hold = np.concatenate([arrays(path, train=False)[0] for path in (args.data/"fadel-val.txt", file)])
    train(records, hold, args.output, args.device, args.epochs, start_from=args.start_from, digest=args.digest,
          wide=args.wide, samples=args.samples, lineage=initial)
    if sources() != initial:
        raise ValueError("Training inputs changed during fitting")
    observations = json.loads((args.output / "report.json").read_text())
    best = min(observations, key=lambda row: row["incorrect_letters"]/row["letters"] + row["ending_errors"]/row["words"])
    output = args.output / f"epoch-{best['epoch']}.bin"
    if sha256(output.read_bytes()).hexdigest() != best["digest"]:
        raise ValueError("Changed keyboard checkpoint")
    (args.output / "selected.json").write_text(json.dumps(best, indent=2))
