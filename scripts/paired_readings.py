"""Paired development measurements, resampled by input line. No passage text in output."""
from argparse import ArgumentParser
from collections import Counter
from pathlib import Path
import json
import subprocess

from eval_font import DAGGER, TTFont, hb, parse_segment, shape_to_diacritized
from measure_news import segments
from probe_options import model_arguments, probe_arguments
from quality_data import digest, require
from quality_score import clusters
from quality_stats import Counts, DRAWS, SEED, intervals

ROOT = Path(__file__).resolve().parents[1]
PINNED = ROOT / "dist/TashkeelKitab.ttf"
TABLES = ROOT / "ios/Resources/ArabicScorer.bin"


def input_rows(data, news, coverage):
    for group, line in enumerate(data.splitlines()):
        if news:
            for row in segments(line, coverage):
                yield group, row
        else:
            for part in line.split(" | "):
                _, tokens = parse_segment(part)
                if tokens:
                    yield group, [(word, [marks]) for word, marks in tokens]


def decode_output(row, raw, ignore_dagger):
    # The normalizer used in the reference scores silently discards nonletters.
    # Reject changed spacing, punctuation, duplicate vowels and damaged text first.
    tokens = raw.split(" ")
    require(len(tokens) == len(row), "wrong word count")
    for (word, variants), token in zip(row, tokens, strict=True):
        units = clusters(token)
        require("".join(u[0] for u in units) == word, "changed spelling")
        require(all(not ("ّ" in u and "ْ" in u) for u in units), "incompatible marks")
        _, marks = parse_segment(token)[1][0]
        if ignore_dagger:
            marks = tuple(m.replace(DAGGER, "") for m in marks)
            variants = [tuple(m.replace(DAGGER, "") for m in v) for v in variants]
        yield word, variants, marks


def token_counts(word, variants, marks):
    require(variants and all(len(v) == len(marks) == len(word) > 0 for v in variants), "unaligned choices")
    # A word must agree with one complete reading. Different variants may
    # independently be acceptable for the narrower last-letter measurement.
    errors = [tuple(a != b for a, b in zip(marks, v, strict=True)) for v in variants]
    final = {v[-1] for v in variants}
    required = "" not in final
    no_mark = final == {""}
    correct = marks[-1] in final
    kasra = "ِ" in marks[-1]
    possible_kasra = any("ِ" in m for m in final)
    support = len(word) > 1 and word.endswith("ا") and all(not v[-1] and "ً" in v[-2] for v in variants)
    return {
        "last": (correct, 1),
        "required": (required and correct, required),
        "null_fp": (no_mark and not correct, no_mark),
        "support_alif": (support and correct and any(marks[-2] == v[-2] for v in variants), support),
        "der": (min(map(sum, errors)), len(word)),
        "wer": (marks not in variants, 1),
        "der_internal": (min(sum(e[:-1]) for e in errors), len(word)-1),
        "wer_internal": (all(any(e[:-1]) for e in errors), 1),
        "excess_kasra": (kasra and not possible_kasra, 1),
        "correct_kasra": (kasra and possible_kasra, 1),
    }


def evaluate(rows, baseline, candidate, *, ignore_dagger):
    by_line, changes = {}, Counter()
    systems = (Counts(), Counts())
    for (line, row), old, new in zip(rows, baseline, candidate, strict=True):
        if line not in by_line:
            by_line[line] = (Counts(), Counts())
        actual = [decode_output(row, raw, ignore_dagger) for raw in (new, old)]
        for pair in zip(*actual, strict=True):
            seen = [token_counts(*reading) for reading in pair]
            for doc, total, metrics in zip(by_line[line], systems, seen, strict=True):
                doc.add(metrics)
                total.add(metrics)
            a, b = (m["last"][0] for m in seen)
            changes["recovered" if a and not b else "lost" if b and not a else
                    "both_correct" if a else "both_incorrect"] += 1
    require(len(by_line) >= 2 and systems[0].rows == sum(changes.values()), "insufficient paired lines")
    def summarize(system):
        output = system.report()
        del output["rates"]["ece"]  # No confidence labels in these corpora.
        return output
    return dict(segments=len(rows), lines=len(by_line), ending_changes=changes,
                candidate=summarize(systems[0]), baseline=summarize(systems[1]),
                intervals95=intervals(by_line, set(systems[0].d)),
                sampling=dict(unit="nonempty input line", seed=SEED, draws=DRAWS),
                diagnostic="Line resampling only. No independent document or grammatical annotation is implied.")


def render(font, plain):
    with TTFont(font) as opened:
        order = opened.getGlyphOrder()
    face = hb.Font(hb.Face(font.read_bytes()))
    return (shape_to_diacritized(face, order, text) for text in plain)


def probe_output(command, plain, mode):
    result = subprocess.run(command, input="".join(line + "\n" for line in plain), text=True,
                            stdout=subprocess.PIPE, check=True)
    for line, raw in zip(plain, result.stdout.splitlines(), strict=True):
        flag, text = raw.split("\t", 1)
        if mode == "editor":
            require(flag.isdecimal() and int(flag) <= len(line.split()), "invalid review count")
        else:
            require(flag == ("accepted" if mode == "committed" else "0"), "wrong keyboard context")
        yield text


def main():
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("corpus", type=Path)
    cli.add_argument("--news", action="store_true")
    cli.add_argument("--mode", choices=("font", "editor", "direct", "committed"), required=True)
    cli.add_argument("--probe", type=Path)
    cli.add_argument("--font", type=Path)
    cli.add_argument("--keys", type=Path)
    cli.add_argument("--prior-sentence", type=Path, help="Compare two editor fits with identical fonts and syntax")
    cli.add_argument("--compare-sukun", action="store_true",
                     help="Compare underlying sukūn against connected reading with the same editor and resources")
    model_arguments(cli)
    args = cli.parse_args()
    keyboard = args.mode in {"direct", "committed"}
    require((args.mode == "font") == (args.probe is None), "provide the native probe only in text modes")
    require(keyboard == bool(args.keys) and keyboard != bool(args.font), "wrong surface resources")
    require(args.mode == "editor" or not (args.sentence or args.selection or args.syntax), "editor resources in another mode")
    require(not args.prior_sentence or args.mode == "editor" and args.sentence and not args.selection,
            "two editor weights without a separate selection policy are required")
    require(not args.compare_sukun or (args.mode == "editor" and not args.prior_sentence),
            "sukūn comparison requires a single editor configuration")
    paths = {k: v for k, v in vars(args).items() if isinstance(v, Path)}
    paths["reference"] = args.font if args.prior_sentence or args.compare_sukun else PINNED
    if args.probe:
        paths["scorer"] = TABLES
    def identities():
        return {k: digest(v) for k, v in paths.items()}
    before = identities()
    coverage = Counter()
    rows = list(input_rows(args.corpus.read_text(encoding="utf-8-sig"), args.news, coverage))
    require(rows, "no aligned segments")
    plain = [" ".join(word for word, _ in row) for _, row in rows]
    if args.mode == "font":
        baseline, candidate = render(PINNED, plain), render(args.font, plain)
    else:
        args_old = [args.probe, PINNED, TABLES]
        if keyboard:
            args_new = [*args_old, args.keys, before["keys"]]
            if args.mode == "committed":
                args_old.append("--committed")
                args_new.append("--committed")
        else:
            providers, _ = probe_arguments(args.sentence, args.selection, args.syntax)
            args_new = [args.probe, args.font, TABLES, *providers]
            if args.compare_sukun:
                args_old = args_new
                args_new = [*args_old, "--underlying-sukun"]
            if args.prior_sentence:
                require(before["prior_sentence"] != before["sentence"], "identical editor fits")
                previous, _ = probe_arguments(args.prior_sentence, None, args.syntax)
                args_old = [args.probe, args.font, TABLES, *previous]
        baseline, candidate = (probe_output(cmd, plain, args.mode) for cmd in (args_old, args_new))
    report = evaluate(rows, baseline, candidate, ignore_dagger=not args.news)
    require(before == identities(), "input changed during measurement")
    report.update(mode=args.mode, sha256=before, coverage=coverage, ignore_dagger=not args.news)
    if args.compare_sukun:
        report["conventions"] = dict(baseline="connected", candidate="underlying_sukun")
    print(json.dumps(report, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
