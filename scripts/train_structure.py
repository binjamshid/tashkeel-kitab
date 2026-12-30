"""Research-only morphology and local dependency hints, never a rule oracle."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import math
from pathlib import Path
from time import monotonic

import numpy as np
import torch
from torch import nn
from structure_data import COUNTS, TRAIN_SHA, passive_counts, prepare, relation_weights


class Structure(nn.Module):
    def __init__(self):
        super().__init__()
        self.chars = nn.Embedding(37, 8, padding_idx=0)
        self.lexical = nn.Embedding(16384, 32, padding_idx=0)
        self.encoder = nn.LSTM(160, 128, 2, batch_first=True, bidirectional=True, dropout=.25)
        self.dropout = nn.Dropout(.22)
        self.output = nn.Linear(256, sum(COUNTS))

    def forward(self, data):
        pieces = self.chars(data[..., :16]).flatten(2)
        index = data[..., 16]
        if self.training:
            index = index * (torch.rand(index.shape, device=index.device) > .25)
        x = torch.cat((pieces, self.lexical(index)), dim=-1)
        context, _ = self.encoder(self.dropout(x))
        return self.output(self.dropout(context)).split(COUNTS, dim=-1)

    def export(self):
        weights = [self.chars.weight, self.lexical.weight]
        for k in range(2):
            for s in (f"_l{k}", f"_l{k}_reverse"):
                x, h, a, b = [getattr(self.encoder, key + s)
                              for key in ("weight_ih", "weight_hh", "bias_ih", "bias_hh")]
                weights.extend((x, h, a+b))
        weights.extend((self.output.weight, self.output.bias))
        raw = bytearray(b"TKSYNT01")
        for tensor in weights:
            values = tensor.detach().cpu().numpy().astype("<f2")
            if not np.isfinite(values).all():
                raise ValueError("Invalid weights")
            raw.extend(values.tobytes())
        return bytes(raw)


def main():
    p = ArgumentParser(description=__doc__)
    p.add_argument("train", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--device", choices=["cpu", "mps"], default="cpu")
    p.add_argument("--epochs", type=int, default=24)
    p.add_argument("--balance-voices", action="store_true",
                   help="Upweight passive subjects using training frequencies, capped at 16")
    args = p.parse_args()
    if args.epochs < 1:
        p.error("Choose at least one epoch")
    (train, val), counts = prepare(args.train)
    args.output.mkdir(exist_ok=False, parents=True)
    print(train.shape, val.shape, counts, flush=True)
    torch.set_num_threads(3)
    torch.manual_seed(128)
    order = np.random.default_rng(128)
    model = Structure().to(args.device)
    optimizer = torch.optim.AdamW(model.parameters(), lr=.003, weight_decay=.01)
    weights = relation_weights(train[..., 18], args.balance_voices)
    relation_weight = torch.tensor(weights, dtype=torch.float32, device=args.device) if args.balance_voices else None
    report = dict(train=TRAIN_SHA, seed=128, counts=counts, torch=str(torch.__version__), relation_weights=weights,
                  device=args.device, epochs=[])
    best = 0.
    for epoch in range(args.epochs):
        start = monotonic()
        model.train()
        indices = order.permutation(len(train))
        for i in range(0, len(train), 128):
            batch = torch.from_numpy(train[indices[i:i+128]]).to(args.device)
            predictions = model(batch)
            loss = 0
            for j, (logits, factor) in enumerate(zip(predictions, [1., .6, 1.4, .35], strict=True)):
                truth = batch[..., 17+j].long()
                ce = nn.functional.cross_entropy(logits.transpose(1, 2), truth, ignore_index=-1,
                                                 weight=relation_weight if j == 1 else None, reduction="none")
                loss = loss + factor * ce.sum() / (truth >= 0).sum().clamp(min=1)
            optimizer.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.)
            optimizer.param_groups[0]["lr"] = .003*(.55+.45*math.cos(math.pi*epoch/args.epochs))
            optimizer.step()
        model.eval()
        scores = np.zeros((4, 2), dtype=np.int64)
        voice = np.zeros(3, dtype=np.int64)
        with torch.no_grad():
            for i in range(0, len(val), 128):
                data = val[i:i+128]
                for j, logits in enumerate(model(torch.from_numpy(data).to(args.device))):
                    pred = logits.argmax(-1).cpu().numpy()
                    truth = data[..., 17+j]
                    if j == 1:
                        voice += passive_counts(truth, pred)
                    mask = truth > 0 if j == 2 else truth >= 0
                    scores[j] += ((pred[mask] == truth[mask]).sum(), mask.sum())
        accuracy = scores[:, 0]/scores[:, 1]
        score = np.dot(accuracy, [1., .5, 1.5, .25])
        hits, targets, predictions = map(int, voice)
        if not targets:
            raise ValueError("No passive subjects on the reserved training validation split")
        record = dict(epoch=epoch+1, elapsed=monotonic()-start, totals=scores.tolist(), accuracy=accuracy.tolist(),
                      passive=dict(correct=hits, total=targets, predicted=predictions,
                                   f1=2*hits/(targets+predictions)))
        if score > best:
            best = score
            data = model.export()
            record.update(digest=sha256(data).hexdigest(), size=len(data))
            (args.output/f"epoch-{epoch+1}.bin").write_bytes(data)
        print(json.dumps(record),flush=True)
        report["epochs"].append(record)
        (args.output/"report.json").write_text(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
