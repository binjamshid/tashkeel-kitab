"""Require two builds of the same face to agree on every rendered glyph and cluster."""
import argparse
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
from random import Random

from eval_font import hb, load_eval_segments
from measure_news import segments
from measure_shaping import CASES


def trace(font, text):
    buf = hb.Buffer()
    buf.add_str(text)
    buf.guess_segment_properties()
    buf.language = "ar"
    hb.shape(font, buf)
    if not buf.glyph_infos or any(i.codepoint == 0 for i in buf.glyph_infos):
        raise ValueError("Empty rendering or missing glyph")
    return [(i.codepoint, i.cluster, p.x_advance, p.y_advance, p.x_offset, p.y_offset)
            for i, p in zip(buf.glyph_infos, buf.glyph_positions, strict=True)]


def challenges():
    yield from CASES
    rng = Random(736)
    for _ in range(1000):
        def word():
            return "".join(rng.choice("ابتثجحخدذرزسشصضطظعغفقكلمنهويأإؤئءةى")
                           + rng.choice([""] * 7 + ["َ", "ِ", "ُ", "ّ", "ِّ", "ْ"])
                           for _ in range(rng.randint(1, 13)))
        yield word() + rng.choice([" ", "، ", "  ", " 123 ", "\u00a0"]) + word()


def compare(previous, candidate, fadel, news):
    raw = [p.read_bytes() for p in (previous, candidate)]
    if raw[0] == raw[1]:
        raise ValueError("Use distinct proof builds")
    fonts = [hb.Font(hb.Face(b)) for b in raw]
    counts = {}
    for label, rows in [
        ("challenges", challenges()),
        ("fadel", (plain for plain, _ in load_eval_segments(fadel))),
        ("news", (" ".join(w for w, _ in row) for row in segments(news.read_text("utf-8-sig"), Counter()))),
    ]:
        n = words = 0
        for n, text in enumerate(rows, 1):
            if trace(fonts[0], text) != trace(fonts[1], text):
                raise ValueError(f"Rendering changed in {label} segment {n}")
            words += len(text.split())
        if not n:
            raise ValueError(f"Empty {label} suite")
        counts[label] = dict(segments=n, words=words)
    return dict(harfbuzz=hb.version_string(), previous=sha256(raw[0]).hexdigest(),
                candidate=sha256(raw[1]).hexdigest(), fadel_sha256=sha256(fadel.read_bytes()).hexdigest(),
                news_sha256=sha256(news.read_bytes()).hexdigest(), matched=counts)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("previous", "candidate", "fadel", "news"):
        parser.add_argument(name, type=Path)
    print(json.dumps(compare(**vars(parser.parse_args())), indent=2))
