"""Pair the same text across compiled and pinned faces, swapping the measurement order."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import math
from pathlib import Path
from statistics import median
from time import perf_counter_ns

import uharfbuzz as hb

ROOT = Path(__file__).resolve().parents[1]
CASES = ("جاء الطالب المجتهد", "في كتابه", "كتب الطالب الدرس في المدرسة",
         "كُتِبَ الدرس", "من طلب العلم نجح", "رأيت الطالبات", "قرأت كتاب الطالب الجديد",
         "في البيت رجل", "الكتاب 123", "قال المعلم إن الطالب مجتهد")


def measure(font, text):
    b = hb.Buffer()
    b.add_str(text)
    b.guess_segment_properties()
    b.language = "ar"
    hb.shape(font, b)
    if not b.glyph_infos or any(g.codepoint == 0 for g in b.glyph_infos):
        raise ValueError("no prediction or missing glyph")


def compare(path, prior):
    data = path.read_bytes()
    original = prior.read_bytes()
    if data == original:
        raise ValueError("the new and original face are identical")
    def load(raw):
        font = hb.Font(hb.Face(hb.Blob(raw)))
        if font.face.glyph_count == 0:
            raise ValueError("invalid font")
        return font
    cold = []
    for n in range(30):
        start = perf_counter_ns()
        measure(load(data), CASES[n % len(CASES)])
        cold.append((perf_counter_ns() - start) / 1e6)
    fonts = load(original), load(data)
    samples = [], []
    for n in range(1000):
        text = CASES[n % len(CASES)]
        for which in ((0, 1) if n // len(CASES) % 2 else (1, 0)):
            start = perf_counter_ns()
            measure(fonts[which], text)
            samples[which].append((perf_counter_ns() - start) / 1e6)
    def p95(t):
        return sorted(t)[math.ceil(.95 * len(t)) - 1]
    return dict(surface="font", target=f"HarfBuzz {hb.version_string()}", provider="in-memory",
                sha256=sha256(data).hexdigest(), baseline_sha256=sha256(original).hexdigest(),
                cold_ms=cold, warm_ms=samples[1], baseline_ms=samples[0],
                p50=median(samples[1]), p95=p95(samples[1]), baseline_p95=p95(samples[0]),
                p95_ratio=p95(samples[1]) / p95(samples[0]))


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("--prior", type=Path, default=ROOT / "dist/TashkeelKitab.ttf")
    args = parser.parse_args()
    result = compare(args.path, args.prior)
    print(json.dumps(result))
    if result["p95_ratio"] > 1.25:
        raise SystemExit("Shaping p95 exceeded 1.25x the paired baseline")
