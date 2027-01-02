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
from train_sentence import HIDDEN, SentenceModel, encode, restore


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


def perturb_history(features, active, hints):
    """Occasionally replace an earlier supplied short ending during fitting only."""
    exposed = ~active & (features[..., 0] > 72) & (hints >= 1) & (hints <= 7)
    noisy = exposed & (torch.rand(hints.shape, device=hints.device) < .14)
    substitute = (torch.rand(hints.shape, device=hints.device)*7).long()+1
    return torch.where(noisy, substitute, hints)


def boundary_loss(auxiliary, states, x, y, active, hints):
    """Train on both ends of the pending word. Never export the auxiliary classifier."""
    start = (active & (x[..., 1] == 1)).float()
    end = (active & (x[..., 0] > 72)).float()
    first = (states * start.unsqueeze(-1)).sum(1)
    last = (states * end.unsqueeze(-1)).sum(1)
    logits = auxiliary(torch.cat([first, last], dim=1))
    target = (y * end.long()).sum(1)
    eligible = ((hints * end.long()).sum(1) == 0).float()
    loss = nn.functional.cross_entropy(logits, target, reduction="none")
    return .12 * (loss * eligible).sum() / eligible.sum().clamp(min=1)


def train(data, validation, out, device, epochs, *, start_from=None, digest=None, wide=False,
          samples=500_000, lineage=None, transfer_from=None):
    if epochs <= 0 or samples <= 0:
        raise ValueError("Expected positive epochs and a positive sample count")
    if bool(start_from) != bool(digest):
        raise ValueError("Supply both initialization and digest")
    if transfer_from not in (None, "editor", "prefix") or (transfer_from and (not start_from or wide)):
        raise ValueError("Large prefix transfer requires one pinned source and no other layout")
    seed = {"editor": 719, "prefix": 727}.get(transfer_from, 716 if start_from else 715)
    torch.manual_seed(seed)
    torch.set_num_threads(3)
    rng = np.random.default_rng(seed)
    if transfer_from == "editor":
        initial = SentenceModel()
        restore(initial, start_from.read_bytes(), digest)
        model = SentenceModel(keyboard=True, large_prefix=True)
        model.load_state_dict(initial.state_dict())
        del initial
    else:
        model = SentenceModel(keyboard=True, wide=wide, large_prefix=transfer_from == "prefix")
        if start_from:
            restore(model, start_from.read_bytes(), digest)
    model = model.to(device)
    auxiliary = None
    parameters = list(model.parameters())
    rate = .0016 if start_from else (.003 if wide else .004)
    if transfer_from:
        auxiliary = nn.Sequential(nn.Linear(4*HIDDEN, 96), nn.Tanh(), nn.Linear(96, 15)).to(device)
        parameters.extend(auxiliary.parameters())
        rate = .001 if transfer_from == "editor" else .00052
    (out/"config.json").write_text(json.dumps(dict(seed=seed, epochs=epochs, device=device, initial_sha256=digest,
                                                    torch=str(torch.__version__), learning_rate=rate,
                                                    layout=model.magic.decode(), samples=samples,
                                                    transfer_from=transfer_from, sources=lineage), indent=2))
    fit = keyboard_index(data)
    held = keyboard_index(validation)
    opt = torch.optim.AdamW(parameters, lr=rate, weight_decay=.002)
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
            if transfer_from == "prefix":
                hints = perturb_history(x, active, hints)
            states = model.hidden_states(x, hints)
            prediction = model.output(states)
            loss = nn.functional.cross_entropy(prediction.transpose(1, 2), y, reduction="none")
            weight = active.float() * (1 + (x[..., 0] > 72).float()) * (hints == 0)
            if transfer_from == "prefix":
                kasra = (x[..., 0] > 72) & ((y % 8) == 6)
                weight = weight * (1 + .07 * kasra.float())
            total = (loss * weight).sum()/weight.sum().clamp(min=1)
            if auxiliary is not None:
                total = total + boundary_loss(auxiliary, states, x, y, active, hints)
            opt.zero_grad(set_to_none=True)
            total.backward()
            torch.nn.utils.clip_grad_norm_(parameters, 1.)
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
    layout = parser.add_mutually_exclusive_group()
    layout.add_argument("--wide", action="store_true", help="Fit the 112-state TKKEYS02 prefix layout")
    layout.add_argument("--transfer-from", choices=("editor", "prefix"),
                        help="Initialize the 192-state TKKEYS03 layout from a pinned editor or TKKEYS03 model")
    parser.add_argument("--samples", type=int, default=500_000, help="Maximum distinct windows per epoch")
    args = parser.parse_args()
    if args.transfer_from and not args.start_from:
        parser.error("--transfer-from requires --start-from and --digest")
    if args.samples < 1 or args.epochs < 1 or bool(args.start_from) != bool(args.digest):
        parser.error("Expected positive training budgets and paired initialization")
    args.output.mkdir(parents=True, exist_ok=False)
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
          wide=args.wide, samples=args.samples, lineage=initial, transfer_from=args.transfer_from)
    if (sources() != initial or
            (args.start_from and sha256(args.start_from.read_bytes()).hexdigest() != args.digest)):
        raise ValueError("Training inputs changed during fitting")
    observations = json.loads((args.output / "report.json").read_text())
    best = min(observations, key=lambda row: row["incorrect_letters"]/row["letters"] + row["ending_errors"]/row["words"])
    output = args.output / f"epoch-{best['epoch']}.bin"
    if sha256(output.read_bytes()).hexdigest() != best["digest"]:
        raise ValueError("Changed keyboard checkpoint")
    (args.output / "selected.json").write_text(json.dumps(best, indent=2))
