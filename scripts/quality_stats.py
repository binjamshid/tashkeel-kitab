"""Document-paired confidence intervals and release floors. NumPy only for resampling."""

from collections import Counter

from quality_data import PROSE, require

SEED = 20261230
DRAWS = 2000
ERRORS = {"der", "wer", "der_internal", "wer_internal", "der_marked", "wer_marked",
          "der_internal_marked", "wer_internal_marked", "null_fp", "excess_kasra"}
PRIMARY = ERRORS | {"carrier", "last", "required", "whole", "correct_kasra", "genitive", "suffix"}
PARSER = {"role", "state", "sign", "status", "governor", "cause", "rationale", "segmentation",
          "head", "high_precision", "high_coverage", "macro_role", "macro_state"}


class Counts:
    def __init__(self):
        self.n = Counter()
        self.d = Counter()
        self.rows = 0

    def add(self, pairs):
        self.rows += 1
        for k, (n, d) in pairs.items():
            self.n[k] += n
            self.d[k] += d

    def report(self):
        rates = {k: self.n[k] / d if d else None for k, d in self.d.items()}
        for key in ("role", "state"):
            values = [v for k, v in rates.items() if k.startswith(key + ":") and v is not None]
            if values:
                rates["macro_" + key] = sum(values) / len(values)
        for key in ("excess_kasra", "correct_kasra"):
            if rates.get(key) is not None:
                rates[key + "_per_1000"] = rates[key] * 1000
        rates["ece"] = sum(abs(self.n[f"bin_{i}_correct"] - self.n[f"bin_{i}_confidence"])
                           for i in range(10)) / self.rows if self.rows else None
        return dict(rows=self.rows, numerator=self.n, denominator=self.d, rates=rates)


def intervals(documents, metrics):
    """Draw the same documents from both systems. Recompute nonlinear F1 within each draw."""
    import numpy as np

    docs = [documents[k] for k in sorted(documents)]
    require(len(docs) >= 2, "at least two independent documents required")
    keys = sorted({k for pair in docs for c in pair for k in c.d if k in metrics or
                   any(k.startswith(key + ":") and "macro_" + key in metrics for key in ("role", "state"))})
    values = np.array([[[[c.n[k], c.d[k]] for k in keys] for c in pair] for pair in docs], dtype=float)
    support = (values[:, :, :, 1] > 0).sum(axis=0)
    rng = np.random.default_rng(SEED)
    chunks = []
    for start in range(0, DRAWS, 64):
        # Cluster bootstrap. Avoid allocating a draws × tokens array.
        weights = rng.multinomial(len(docs), np.full(len(docs), 1 / len(docs)),
                                  size=min(64, DRAWS - start))
        totals = (weights @ values.reshape(len(docs), -1)).reshape(-1, 2, len(keys), 2)
        n, d = totals[..., 0], totals[..., 1]
        chunks.append(np.divide(n, d, out=np.full_like(n, np.nan), where=d > 0))
    rates = np.concatenate(chunks)
    result = {}
    for metric in sorted(metrics):
        if metric.startswith("macro_"):
            columns = [i for i, k in enumerate(keys) if k.startswith(metric[6:] + ":")]
            if not columns:
                continue
            # A class predicted only by one system has no F1 denominator for the other.
            parts = []
            for system in range(2):
                used = [i for i in columns if support[system, i]]
                if not used:
                    break
                parts.append(rates[:, system, :][:, used].mean(axis=1))
            if len(parts) != 2:
                continue
            candidate, baseline = parts
        else:
            if metric not in keys or min(support[:, keys.index(metric)]) < 2:
                continue
            candidate, baseline = rates[:, :, keys.index(metric)].T
        delta = candidate - baseline
        if np.isfinite(delta).all():
            result[metric] = {k: np.quantile(v, [.025, .975]).tolist() for k, v in
                              (("candidate", candidate), ("baseline", baseline), ("delta", delta))}
    return result


def compare(group, surface, documents):
    require(documents, "missing comparison group")
    counts = [Counts(), Counts()]
    for pair in documents.values():
        for total, doc in zip(counts, pair, strict=True):
            total.rows += doc.rows
            total.n.update(doc.n)
            total.d.update(doc.d)
    current, prior = [c.report() for c in counts]
    if group in {"ambiguity", "partial"}:
        floors = {"ambiguous_top3" if group == "ambiguity" else "match_partial": .95}
        metrics = set(floors)
    else:
        metrics = PRIMARY | (PARSER if surface == "editor" else set())
        floors = {}
        if group in PROSE:
            floors.update(carrier=.95 if surface == "editor" else .90, required=.90)
            if surface == "editor":
                floors.update(macro_role=.90, macro_state=.90, sign=.90,
                              high_precision=.98, high_coverage=.80)
        else:
            metrics = {"whole", "last", "carrier", "der", "wer"}
    ci = intervals(documents, metrics) if len(documents) >= 2 else {}
    failures, delta = [], {}
    for key in sorted(metrics):
        denom = key.removeprefix("macro_")
        if key not in ci or min(c.d[denom] for c in counts) < 100:
            failures.append("sparse:" + key)
            continue
        delta[key] = current["rates"][key] - prior["rates"][key]
        if key in floors and ci[key]["candidate"][0] < floors[key]:
            failures.append("floor:" + key)
        lo, hi = ci[key]["delta"]
        if (lo > 0 if key in ERRORS else hi < 0):
            failures.append("regression:" + key)
        if group in PROSE:
            if key == "excess_kasra" and delta[key] >= 0 and prior["rates"][key] > 0:
                failures.append("no_improvement:" + key)
            if key in {"genitive", "correct_kasra"} and delta[key] < 0:
                failures.append("loss:" + key)
    return dict(candidate=current, baseline=prior, documents=len(documents), delta=delta,
                intervals=ci, failures=failures)
