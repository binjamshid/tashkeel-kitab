"""Compare CPU Swift logits-derived readings with independent NumPy recurrence."""
import argparse
from hashlib import sha256
from pathlib import Path
import subprocess

import numpy as np
from scorer import parse
from sentence_data import encode
from structure_data import vector

CASES = (
    "من", "وما إن جاءهم", "من يطلب العلم ينفع الناس",
    "رفع الحارس العلم في الصباح", "عَلِمَ الكاتب الخبر", "كُتِبَ الدرس في المدرسة",
    "أضاءت مصابيح المدينة شوارعها وطرقاتها", "هذا تلميذ يدرس في جامعة عريقة في المدينة",
    "تعلّم الصغار كيف يجتهدون في طلب العلم ليصيروا نافعين لمجتمعهم ويخدموا أهلهم وأصدقاءهم",
)
BYTE_COUNT = 4567526


def decode(raw):
    # Inferring the surface from width would give a TKKEYS03 reader
    # access to a whole sentence during the comparison.
    layouts = {b"TKBIDI01": (BYTE_COUNT, 192, "editor"), b"TKKEYS01": (621542, 64, "keys"),
               b"TKKEYS02": (1671206, 112, "keys"), b"TKKEYS03": (BYTE_COUNT, 192, "keys"),
               b"TKSYNT01": (2455228, 128, "syntax")}
    size, h, mode = layouts.get(bytes(raw[:8]), (0, 0, None))
    if not size or len(raw) != size:
        raise ValueError("Invalid sentence artifact")
    values = np.frombuffer(raw, dtype="<f2", offset=8).astype(np.float32)
    if not np.isfinite(values).all():
        raise ValueError("Invalid sentence weights")
    cursor = 0
    def take(*shape):
        nonlocal cursor
        n = int(np.prod(shape))
        array = values[cursor:cursor+n].reshape(shape)
        cursor += n
        return array
    syntax = mode == "syntax"
    embeddings = ([take(37, 8), take(16384, 32)] if syntax else
                  [take(145, 80), take(17, 16), take(17, 16), take(15, 16)])
    units = 160 if syntax else 128
    recurrent = [(take(4*h, units if i < 2 else 2*h), take(4*h, h), take(4*h))
                 for i in range(4 if syntax else 6)]
    labels = 50 if syntax else 15
    output = take(labels, 2*h), take(labels)
    if cursor != len(values) or any(np.any(x[0]) for x in embeddings):
        raise ValueError("Invalid padding or size")
    return embeddings, recurrent, output, mode


def forward(model, text):
    embeddings, layers, (head, bias), mode = model
    words = [parse(word) for word in text.split()]
    if not words or any(word is None for word in words):
        raise ValueError("Bad comparison input")
    hidden = layers[0][1].shape[1]
    if mode == "syntax":
        n, width = len(words), 32
        X = np.zeros((width, 160), dtype=np.float32)
        for i, (bare, _, _) in enumerate(words):
            codes = vector(bare)
            X[i, :128] = embeddings[0][codes[:16]].reshape(-1)
            X[i, 128:] = embeddings[1][codes[-1]]
    else:
        if mode == "keys":
            words = words[-3:]
        features = np.array(encode([(word, code) for word, code, _ in words]), dtype=np.int32)
        n = len(features)
        width = next(w for w in (16, 32, 64, 128) if n <= w)
        X = np.zeros((width, 128), dtype=np.float32)
        X[:n] = np.concatenate([table[features[:, i]] for i, table in enumerate(embeddings)], axis=1)
    for k in range(len(layers)//2):
        out = np.zeros((width, hidden*2), dtype=np.float32)
        for direction in range(2):
            W, R, b = layers[k*2+direction]
            inputs = X @ W.T + b
            h, state = np.zeros((2, hidden), dtype=np.float32)
            for t in (reversed(range(width)) if direction else range(width)):
                gates = inputs[t] + R @ h
                i, f, _, o = (1 / (1 + np.exp(-gates))).reshape(4, hidden)
                state = f*state + i*np.tanh(gates[2*hidden:3*hidden])
                h = o * np.tanh(state)
                out[t, direction*hidden:(direction+1)*hidden] = h
        X = out
    logits = X[:n] @ head.T + bias
    if mode == "syntax":
        result = []
        for i, scores in enumerate(logits):
            pos, relation, tag, dist = (int(field.argmax()) for field in np.split(scores, [14, 26, 33]))
            head = i-dist if dist <= 8 else i+dist-8
            result.append([pos, relation, tag, head if 0 <= head < n and head != i else -1])
        return result
    result = []
    for (_, _, _, hint), scores in zip(features, logits, strict=True):
        compatible = [c for c in range(15) if (not (hint & 8) or c & 8)
                      and (not (hint & 7) or (hint & 7) == (c & 7))]
        result.append(max(compatible, key=scores.__getitem__))
    return bytes(result[-len(words[-1][0]):] if mode == "keys" else result)


def compare(file, program, cases=CASES):
    raw = file.read_bytes()
    model = decode(raw)
    digest = sha256(raw).hexdigest()
    mode = model[3]
    p = subprocess.run([program, file, digest, mode], input="\n".join(cases)+"\n", capture_output=True,
                       text=True, check=True)
    letters = 0
    for i, (text, output) in enumerate(zip(cases, p.stdout.splitlines(), strict=True)):
        if mode == "syntax":
            expected = forward(model, text)
            if [list(map(int, row.split(","))) for row in output.split()] != expected:
                raise ValueError(f"Syntax mismatch in case {i}")
            letters += len(expected)*4
            continue
        if mode == "keys" and text.split()[:-1] != output.split()[:-1]:
            raise ValueError("Changed prefix")
        items = [parse(w) for w in output.split()]
        if [w[0] for w in items] != [parse(t)[0] for t in text.split()]:
            raise ValueError(f"Changed bases in case {i}")
        expected = forward(model, text)
        if b"".join(w[1] for w in (items[-1:] if mode == "keys" else items)) != expected:
            raise ValueError(f"Prediction mismatch in case {i}")
        letters += len(expected)
    if not letters:
        raise ValueError("No letters compared")
    print(f"Swift and NumPy agree on {letters} {mode} predictions in {len(cases)} inputs. {digest}")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("file", type=Path)
    p.add_argument("program", type=Path)
    args = p.parse_args()
    compare(args.file, args.program)
