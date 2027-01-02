"""Small NumPy character models for the offline experiment. All weights train on CPU."""
import json
from hashlib import sha256

import numpy as np

from scorer import LETTERS, VOWELS

FORMAT = "TKNEURAL01"
CLASSES = 15  # null, seven vowels, shadda and shadda plus non-sukun vowels
EMBED = 12
HIDDEN = 32


def softmax(logits):
    values = np.exp(logits - logits.max(axis=-1, keepdims=True))
    return values / values.sum(axis=-1, keepdims=True)


def cross_entropy(logits, truth):
    p = softmax(logits)
    idx = np.arange(len(truth)), truth
    loss = -np.log(p[idx].clip(min=1e-30)).mean()
    p[idx] -= 1
    return loss, p / len(truth)


def recurrent(x, weight):
    """Elman recurrence over a complete word, all words in a batch have equal length."""
    states = np.zeros((len(x), x.shape[1] + 1, HIDDEN), dtype=x.dtype)
    for i in range(x.shape[1]):
        states[:, i+1] = np.tanh(np.concatenate((x[:, i], states[:, i]), axis=1) @ weight)
    return states


def through_time(x, weight, states, delta):
    dx = np.empty_like(x)
    dw = np.zeros_like(weight)
    carry = 0
    for i in reversed(range(x.shape[1])):
        d = (delta[:, i] + carry) * (1 - states[:, i+1] ** 2)
        dw += np.concatenate((x[:, i], states[:, i]), axis=1).T @ d
        back = d @ weight.T
        dx[:, i], carry = back[:, :EMBED], back[:, EMBED:]
    return dx, dw


def embedding_gradient(ids, delta):
    # Reduce by character rather than scattering each feature separately.
    indices = ids.ravel()
    values = delta.reshape(-1, EMBED)
    return np.stack([np.bincount(indices, weights=column, minlength=len(LETTERS)+1)
                     for column in values.T], axis=1).astype(delta.dtype)


class Model:
    def __init__(self, encoder, context, heads, roles=(), seed=42):
        if encoder not in ("conv", "rnn") or context not in ("left", "both") or heads not in ("joint", "split"):
            raise ValueError("Unknown model configuration")
        self.config = dict(encoder=encoder, context=context, heads=heads, roles=list(roles))
        self.p = {}
        rng = np.random.default_rng(seed)

        def matrix(key, n, m):
            self.p[key] = (rng.standard_normal((n, m)) * (2 / (n + m)) ** .5).astype(np.float32)

        matrix("embedding", len(LETTERS)+1, EMBED)
        if encoder == "conv":
            matrix("kernel", EMBED*5, HIDDEN)
        else:
            for key in ("forward", "backward"):
                matrix(key, EMBED+HIDDEN, HIDDEN)
        matrix("mix", HIDDEN if encoder == "conv" else 2*HIDDEN, HIDDEN)
        matrix("neighbors", EMBED*(8 if context == "left" else 16), HIDDEN)
        self.p["bias"] = np.zeros(HIDDEN, dtype=np.float32)
        matrix("mark", HIDDEN, CLASSES)
        if heads == "split":
            self.p["final"] = self.p["mark"].copy()
        if roles:
            matrix("role", HIDDEN, len(roles))

    def forward(self, words, neighbors):
        p = self.p
        n, length = words.shape
        # Left mode physically slices off all following word features before lookup.
        ids = neighbors[:, :p["neighbors"].shape[0] // EMBED]
        context = p["embedding"][ids].reshape(n, -1)
        if "kernel" in p:
            padded = np.pad(words, ((0, 0), (2, 2)))
            local_ids = np.lib.stride_tricks.sliding_window_view(padded, 5, axis=1)
            x = p["embedding"][local_ids].reshape(n*length, -1)
            local = np.tanh(x @ p["kernel"])
            cache = (local_ids, x)
        else:
            x = p["embedding"][words]
            f = recurrent(x, p["forward"])
            b = recurrent(x[:, ::-1], p["backward"])
            local = np.concatenate((f[:, 1:], b[:, :0:-1]), axis=2).reshape(n*length, -1)
            cache = (words, x, f, b)
        z = (local @ p["mix"]).reshape(n, length, HIDDEN)
        z += (context @ p["neighbors"] + p["bias"])[:, None, :]
        h = np.tanh(z)
        logits = (h.reshape(-1, HIDDEN) @ p["mark"]).reshape(n, length, CLASSES)
        if "final" in p:
            logits[:, -1] = h[:, -1] @ p["final"]
        role = h[:, -1] @ p["role"] if "role" in p else None
        return logits, role, (h, ids, context, local, cache)

    def gradients(self, words, neighbors, truth, roles):
        p = self.p
        logits, role, (h, ids, context, local, cache) = self.forward(words, neighbors)
        loss, delta = cross_entropy(logits.reshape(-1, CLASSES), truth.ravel())
        d = delta.reshape(logits.shape)
        g = {}
        if "final" in p:
            g["final"] = h[:, -1].T @ d[:, -1]
            last = d[:, -1] @ p["final"].T
            d[:, -1] = 0
        g["mark"] = h.reshape(-1, HIDDEN).T @ delta
        dh = (delta @ p["mark"].T).reshape(h.shape)
        if "final" in p:
            dh[:, -1] = last
        if role is not None:
            valid = roles >= 0
            g["role"] = np.zeros_like(p["role"])
            if valid.any():
                aux, dr = cross_entropy(role[valid], roles[valid])
                loss += .25 * aux
                g["role"] = .25 * h[valid, -1].T @ dr
                dh[valid, -1] += .25 * dr @ p["role"].T
        dz = dh * (1 - h*h)
        dc = dz.sum(axis=1)
        g["bias"] = dc.sum(axis=0)
        g["neighbors"] = context.T @ dc
        g["mix"] = local.T @ dz.reshape(-1, HIDDEN)
        dl = dz.reshape(-1, HIDDEN) @ p["mix"].T
        if "kernel" in p:
            local_ids, x = cache
            dk = dl * (1 - local*local)
            g["kernel"] = x.T @ dk
            dx = dk @ p["kernel"].T
        else:
            local_ids, x, f, b = cache
            df, db = np.split(dl.reshape(*words.shape, -1), 2, axis=2)
            dx, g["forward"] = through_time(x, p["forward"], f, df)
            reverse, g["backward"] = through_time(x[:, ::-1], p["backward"], b, db[:, ::-1])
            dx += reverse[:, ::-1]
        # Accumulate repeated IDs including learned boundary 0.
        g["embedding"] = embedding_gradient(local_ids, dx)
        g["embedding"] += embedding_gradient(ids, dc @ p["neighbors"].T)
        return float(loss), g

    def save(self, path, quantized):
        metadata = dict(format=FORMAT, letters=LETTERS, vowels=VOWELS,
                        config=self.config, quantized=quantized)
        data = {"metadata": np.array(json.dumps(metadata, sort_keys=True))}
        for key, value in self.p.items():
            if not np.isfinite(value).all():
                raise ValueError("Non-finite weight")
            if quantized:
                scale = np.float32(np.abs(value).max() / 127 or 1)
                data[key + "_scale"] = scale
                value = np.rint(value / scale).clip(-127, 127).astype(np.int8)
            data[key] = value
        with path.open("xb") as dest:
            np.savez(dest, **data)
        return sha256(path.read_bytes()).hexdigest()

    @classmethod
    def load(cls, path, digest):
        if sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError("Artifact checksum mismatch")
        with np.load(path, allow_pickle=False) as archive:
            meta = json.loads(str(archive["metadata"]))
            if (meta["format"], meta["letters"], meta["vowels"]) != (FORMAT, LETTERS, VOWELS):
                raise ValueError("Incompatible neural artifact")
            model = cls(**meta["config"])
            for key, expected in model.p.items():
                value = archive[key]
                if value.shape != expected.shape or value.dtype != (np.int8 if meta["quantized"] else np.float32):
                    raise ValueError("Invalid weight")
                if meta["quantized"]:
                    scale = archive[key + "_scale"]
                    if scale.shape or scale.dtype != np.float32 or not scale > 0:
                        raise ValueError("Invalid scale")
                    value = value.astype(np.float32) * scale
                if not np.isfinite(value).all():
                    raise ValueError("Non-finite weight")
                model.p[key] = value
            return model


def train(model, batches, epochs, seed):
    """Adam with identical seeded word permutations across candidates."""
    rng = np.random.default_rng(seed)
    first = {k: np.zeros_like(v) for k, v in model.p.items()}
    second = {k: np.zeros_like(v) for k, v in model.p.items()}
    step = 0
    for _ in range(epochs):
        for batch in batches(rng):
            step += 1
            loss, grads = model.gradients(*batch)
            if not np.isfinite(loss):
                raise ValueError("Non-finite training loss")
            for k, g in grads.items():
                first[k] = .9 * first[k] + .1 * g
                second[k] = .999 * second[k] + .001 * g*g
                m = first[k] / (1 - .9**step)
                v = second[k] / (1 - .999**step)
                model.p[k] -= .003 * m / (np.sqrt(v) + 1e-8)
    if not step:
        raise ValueError("No gradient updates")
    return step
