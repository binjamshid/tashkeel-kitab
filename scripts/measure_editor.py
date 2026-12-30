"""Run the shared editor on a local development split. Print counts, never passages."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import tempfile

from probe_options import model_arguments, probe_arguments
from eval_font import DAGGER, load_eval_segments, parse_segment

ROOT = Path(__file__).resolve().parents[1]


def measure(corpus, *, editor=None, model=None, font=None, sentence=None, selection=None, syntax=None):
    ios = ROOT / "ios"
    font = font or ROOT / "dist/TashkeelKitab.ttf"
    model = model or ios / "Resources/ArabicScorer.bin"
    params, identities = probe_arguments(sentence, selection, syntax)
    rows = load_eval_segments(corpus)
    if not rows:
        raise ValueError("Empty diagnostic")
    with tempfile.TemporaryDirectory() as temp:
        binary = Path(temp) / "measure"
        shared = ios / "Shared"
        if editor is not None:
            import shutil
            shutil.copyfile(editor, binary)
            binary.chmod(0o700)
        else:
            subprocess.run(["xcrun", "swiftc", "-Xcc", "-DACCELERATE_NEW_LAPACK", "-swift-version", "5", "-O", "-whole-module-optimization",
                            *sorted(shared.glob("Arabic*.swift")), shared / "EngineGlyph.swift",
                            shared / "TashkeelEngine.swift", ios / "Tools/measure_corpus.swift",
                            "-o", binary], check=True)
        for resource in ("Witnesses.json", "tanzil-plain.txt", "ArabicScorer-policy.json"):
            (Path(temp) / resource).write_bytes((ios / "Resources" / resource).read_bytes())
        p = subprocess.run([binary, font, model, *params], input="".join(raw + "\n" for raw, _ in rows),
                           text=True, stdout=subprocess.PIPE, check=True)
    words = letters = errors = bad_words = final = extra_kasra = true_kasra = uncertain = 0
    for (text, gold), output in zip(rows, p.stdout.splitlines(), strict=True):
        count, actual = output.split("\t", 1)
        uncertain += int(count)
        plain, prediction = parse_segment(actual)
        if plain != text:
            raise ValueError("Unexpected change in base letters")
        for (bare, expected), (returned, got) in zip(gold, prediction, strict=True):
            if bare != returned:
                raise ValueError("Unexpected alignment change")
            words += 1
            letters += len(bare)
            mismatches = [a.replace(DAGGER, "") != b.replace(DAGGER, "")
                          for a, b in zip(expected, got, strict=True)]
            errors += sum(mismatches)
            bad_words += any(mismatches)
            final += not mismatches[-1]
            if "ِ" in got[-1]:
                true_kasra += "ِ" in expected[-1]
                extra_kasra += "ِ" not in expected[-1]
    return dict(**identities, font_sha256=sha256(font.read_bytes()).hexdigest(), diagnostic_sha256=sha256(corpus.read_bytes()).hexdigest(),
                model_sha256=sha256(model.read_bytes()).hexdigest(), segments=len(rows), words=words,
                letters=letters, incorrect_letters=errors, incorrect_words=bad_words, correct_endings=final,
                correct_final_kasra=true_kasra, false_final_kasra=extra_kasra,
                flagged=uncertain, DER=100 * errors / letters, WER=100 * bad_words / words)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("diagnostic", type=Path)
    parser.add_argument("--model", type=Path)
    model_arguments(parser)
    parser.add_argument("--editor", type=Path, help="Reuse an already compiled local measure_corpus tool")
    parser.add_argument("--font", type=Path)
    args = parser.parse_args()
    print(json.dumps(measure(args.diagnostic, model=args.model, editor=args.editor, font=args.font, sentence=args.sentence,
                             selection=args.selection, syntax=args.syntax), indent=2))
