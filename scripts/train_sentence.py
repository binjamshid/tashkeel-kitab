"""Train an offline, bidirectional Arabic mark predictor using locally supplied text.

PyTorch is a training-only dependency. Exported weights are plain little-endian
floats, never executable code. The evaluation split is not used for fitting.
"""
import argparse
from hashlib import sha256
import json
import math
from pathlib import Path
import random
from time import monotonic
from tempfile import TemporaryDirectory

import numpy as np
import torch
from torch import nn

from sentence_data import arrays, reserved_rows

WIDTHS = (16, 32, 64, 128)
HIDDEN = 192
LAYERS = 3
MAGIC = b"TKBIDI01"


class SentenceModel(nn.Module):
    def __init__(self, *, keyboard=False, wide=False, large_prefix=False):
        super().__init__()
        self.symbol = nn.Embedding(145, 80, padding_idx=0)
        self.start = nn.Embedding(17, 16, padding_idx=0)
        self.end = nn.Embedding(17, 16, padding_idx=0)
        self.hint = nn.Embedding(15, 16, padding_idx=0)
        self.keyboard = keyboard
        if (wide and large_prefix) or ((wide or large_prefix) and not keyboard):
            raise ValueError("Choose a single keyboard layout")
        if large_prefix:
            self.magic, hidden = b"TKKEYS03", HIDDEN
        elif keyboard:
            self.magic, hidden = (b"TKKEYS02", 112) if wide else (b"TKKEYS01", 64)
        else:
            self.magic, hidden = MAGIC, HIDDEN
        self.encoder = nn.LSTM(128, hidden, LAYERS, batch_first=True, bidirectional=True,
                               dropout=.18 if wide or large_prefix else .24)
        self.dropout = nn.Dropout(.12 if wide or large_prefix else .18)
        self.output = nn.Linear(hidden * 2, 15)

    def hidden_states(self, features, hints):
        inputs = torch.cat((self.symbol(features[..., 0]), self.start(features[..., 1]),
                            self.end(features[..., 2]), self.hint(hints)), dim=-1)
        context, _ = self.encoder(self.dropout(inputs))
        return self.dropout(context)

    def forward(self, features, hints):
        return self.output(self.hidden_states(features, hints))


def weights(model):
    yield from (layer.weight for layer in (model.symbol, model.start, model.end, model.hint))
    for k in range(LAYERS):
        for suffix in (f"_l{k}", f"_l{k}_reverse"):
            parts = [getattr(model.encoder, name + suffix)
                     for name in ("weight_ih", "weight_hh", "bias_ih", "bias_hh")]
            yield parts[0]
            yield parts[1]
            yield parts[2] + parts[3]
    yield model.output.weight
    yield model.output.bias


@torch.no_grad()
def encode(model):
    data = bytearray(model.magic)
    for tensor in weights(model):
        values = tensor.detach().cpu().numpy().astype("<f2")
        if not np.isfinite(values).all():
            raise ValueError("Nonfinite weights")
        data.extend(values.tobytes())
    return bytes(data)


def restore(model, raw, digest):
    """Load an authenticated predictor as an initialization without pickle."""
    expected = {MAGIC: 4_567_526, b"TKKEYS01": 621_542, b"TKKEYS02": 1_671_206,
                b"TKKEYS03": 4_567_526}
    if (model.keyboard != (model.magic != MAGIC) or sha256(raw).hexdigest() != digest or raw[:8] != model.magic
            or len(raw) != expected.get(model.magic)):
        raise ValueError("Invalid predictor initialization")
    values = np.frombuffer(raw, dtype="<f2", offset=8).astype(np.float32)
    if not np.isfinite(values).all():
        raise ValueError("Invalid weights")
    cursor = 0
    for layer in (model.symbol, model.start, model.end, model.hint):
        if np.any(values[cursor:cursor+layer.embedding_dim]):
            raise ValueError("Nonzero padding")
        cursor += layer.weight.numel()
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


def batches(records, rng, batch_letters):
    lengths = (records[..., 0] != 0).sum(axis=1)
    pairs = []
    lower = 0
    for width in WIDTHS:
        indices = np.where((lengths > lower) & (lengths <= width))[0]
        if rng is not None:
            rng.shuffle(indices)
        size = min(512, batch_letters // width)
        pairs.extend((idx, width) for idx in np.array_split(indices, max(1, math.ceil(len(indices)/size))) if len(idx))
        lower = width
    if rng is not None:
        rng.shuffle(pairs)
    return pairs


def batch(records, pair, device):
    indices, width = pair
    return torch.from_numpy(records[indices, :width].astype(np.int32)).to(device)


@torch.no_grad()
def evaluate(model, records, device, batch_letters, *, owned=None):
    model.eval()
    stats = np.zeros(6, dtype=np.int64)
    for pair in batches(records, None, batch_letters):
        data = batch(records, pair, device)
        pred = model(data, torch.zeros_like(data[..., 3])).argmax(-1).cpu().numpy()
        truth = data.cpu().numpy()
        mask = truth[..., 0] > 0
        if owned is not None:
            indices, width = pair
            mask &= owned[indices, :width]
        final = (truth[..., 0] > 72) & mask
        target = truth[..., 3]
        errors = pred != target
        kasra = (pred & 7) == 6
        stats += (mask.sum(), (mask & errors).sum(), final.sum(), (final & errors).sum(),
                  (final & kasra & ((target & 7) == 6)).sum(), (final & kasra & ((target & 7) != 6)).sum())
    letters, wrong, words, endings, true_k, false_k = map(int, stats)
    if not letters or not words:
        raise ValueError("Empty validation")
    return dict(letters=letters, wrong=wrong, words=words, ending_errors=endings,
                der=wrong/letters, final_accuracy=1-endings/words, correct_kasra=true_k, excess_kasra=false_k)


def train(model, train_data, val_data, destination, epochs, batch_letters, seed, device, *, rate=.0025):
    rng = np.random.default_rng(seed)
    opt = torch.optim.AdamW(model.parameters(), lr=rate, weight_decay=.002)
    best = math.inf
    report = []
    for epoch in range(1, epochs+1):
        model.train()
        order = batches(train_data, rng, batch_letters)
        start = monotonic()
        for i, pair in enumerate(order):
            data = batch(train_data, pair, device)
            y = data[..., 3].long()
            shown = (torch.rand(y.shape, device=device) < .12) & (torch.rand((len(y), 1), device=device) < .4)
            hints = y * shown
            logits = model(data, hints)
            loss = nn.functional.cross_entropy(logits.transpose(1, 2), y, reduction="none")
            weight = (data[..., 0] > 0).float() + .6 * (data[..., 0] > 72).float()
            weight *= (hints == 0)
            loss = (loss * weight).sum() / weight.sum().clamp(min=1)
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            step = (epoch-1 + i/len(order)) / epochs
            lr = rate * min(1., ((epoch-1)*len(order)+i+30)/300) * (.1 + .9*(1+math.cos(math.pi*step))/2)
            opt.param_groups[0]["lr"] = lr
            opt.step()
            if i % 100 == 0:
                print(f"epoch {epoch} {i}/{len(order)} loss {loss.item():.4f} elapsed {monotonic()-start:.1f}", flush=True)
        row = evaluate(model, val_data, device, batch_letters)
        score = row["der"] + row["ending_errors"]/row["words"]
        row.update(epoch=epoch, elapsed=monotonic()-start)
        if score < best:
            best = score
            raw = encode(model)
            row.update(sha256=sha256(raw).hexdigest(), bytes=len(raw))
            (destination / f"epoch-{epoch}.bin").write_bytes(raw)
        report.append(row)
        (destination / "epochs.json").write_text(json.dumps(report, indent=2))
        print(json.dumps(row), flush=True)
    return report


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--train", type=Path, required=True)
    p.add_argument("--validation", type=Path, required=True)
    p.add_argument("--output", type=Path, required=True)
    p.add_argument("--device", choices=["cpu", "mps", "cuda"], default="cpu")
    p.add_argument("--first-register", type=Path,
                   help="For a mixed run, require this prefix and validate on a reserved slice after it")
    p.add_argument("--start-from", type=Path, help="Resume from a checked TKBIDI01 export with a fresh optimizer")
    p.add_argument("--digest", help="SHA-256 of the initial weights")
    p.add_argument("--epochs", type=int, default=12)
    p.add_argument("--seed", type=int, default=42)
    p.add_argument("--batch-letters", type=int, default=12288)
    args = p.parse_args()
    if bool(args.start_from) != bool(args.digest):
        p.error("Supply both initialization and digest")
    if args.epochs <= 0 or args.batch_letters < 128:
        raise ValueError("Invalid training budget")
    digests = [sha256(path.read_bytes()).hexdigest() for path in (args.train, args.validation)]
    if digests[0] == digests[1]:
        raise ValueError("Validation must be separate from training")
    torch.set_num_threads(4)
    random.seed(args.seed)
    torch.manual_seed(args.seed)
    model = SentenceModel()
    if args.start_from:
        restore(model, args.start_from.read_bytes(), args.digest)
    rate = .0008 if args.start_from else .0025
    args.output.mkdir(parents=True, exist_ok=False)
    train_data, tr = arrays(args.train, train=True)
    val_data, va = arrays(args.validation, train=False)
    other = None
    if args.first_register is not None:
        with TemporaryDirectory(dir=args.output) as temp:
            path = Path(temp) / "reserved.txt"
            reserved_rows(args.train, args.first_register, path, 100_000)
            extra, stats = arrays(path, train=False)
            val_data = np.concatenate((val_data, extra))
            other = dict(reserved=stats, prefix_sha256=sha256(args.first_register.read_bytes()).hexdigest(),
                         held_sha256=sha256(path.read_bytes()).hexdigest())
    config = dict(secondary=other, train_sha256=digests[0], validation_sha256=digests[1], train=tr, validation=va,
                  device=args.device, seed=args.seed, batch_letters=args.batch_letters, epochs=args.epochs,
                  initial_sha256=args.digest, learning_rate=rate,
                  torch=str(torch.__version__), numpy=np.__version__,
                  code={name: sha256(Path(__file__).with_name(name).read_bytes()).hexdigest()
                        for name in ("train_sentence.py", "sentence_data.py", "scorer.py")})
    (args.output / "config.json").write_text(json.dumps(config, indent=2))
    report = train(model.to(args.device), train_data, val_data, args.output, args.epochs,
                   args.batch_letters, args.seed, args.device, rate=rate)
    if ([sha256(path.read_bytes()).hexdigest() for path in (args.train, args.validation)] != digests
            or (args.start_from and sha256(args.start_from.read_bytes()).hexdigest() != args.digest)
            or (args.first_register and sha256(args.first_register.read_bytes()).hexdigest() != other["prefix_sha256"])):
        raise ValueError("Training inputs changed during fitting")
    best = min(report, key=lambda row: row["der"] + row["ending_errors"]/row["words"])
    if sha256((args.output / f"epoch-{best['epoch']}.bin").read_bytes()).hexdigest() != best["sha256"]:
        raise ValueError("Exported weights changed")
    (args.output / "selected.json").write_text(json.dumps(best, indent=2))


if __name__ == "__main__":
    main()
