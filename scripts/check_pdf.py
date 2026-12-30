"""Compare the Kitab PDF drawing, source layer and copied Unicode on macOS."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory

from check_font_port import prediction_examples
from fontTools.ttLib import TTFont
from quality_data import digest, require


ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "base/Kitab-Regular.woff2"
PROBE = ROOT / "ios/Tools/check_pdf.swift"


def compare(expected, observed):
    require(len(expected) == len(observed) > 0, "missing or additional PDF pages")
    mismatches = [i for i, (a, b) in enumerate(zip(expected, observed, strict=True), 1) if a != b]
    return dict(total=len(expected), exact=len(expected) - len(mismatches), changed_pages=mismatches)


def poppler_text(raw):
    # Poppler inserts embeddings around directional runs even in plain text.
    # None of the fixed inputs contain these controls or embedded line breaks.
    pages = raw.split("\f")
    require(pages.pop() == "", "truncated text extraction")
    return [re.sub("[\u202a\u202b\u202c]", "", page.rstrip("\n")) for page in pages]


def raster_digest(data):
    # At the fixed page dimensions and scale Poppler emits an 8-bit PGM.
    header = b"P5\n940 157\n255\n"
    pixels = data[len(header):]
    require(data.startswith(header) and len(pixels) == 940 * 157, "incorrect raster dimensions")
    require(pixels.count(255) < len(pixels) - 32, "blank page")
    edges = pixels[:940] + pixels[-940:] + pixels[::940] + pixels[939::940]
    require(min(edges) == 255, "ink touches the page edge")
    return sha256(pixels).hexdigest()


def images(pdf, count):
    prefix = pdf.with_suffix("")
    subprocess.run(["pdftoppm", "-scale-to", "940", "-gray", pdf, prefix], check=True)
    paths = sorted(pdf.parent.glob(prefix.name + "-*.pgm"))
    require(len(paths) == count, "rendered page count differs")
    hashes = [raster_digest(path.read_bytes()) for path in paths]
    require(len(set(hashes)) > count // 2, "insufficient distinct page drawings")
    return hashes


def exercise(directory, face, examples):
    program = directory / "probe"
    subprocess.run(["xcrun", "swiftc", "-swift-version", "5", PROBE, "-o", program], check=True)
    original = directory / "Kitab.ttf"
    with TTFont(BASE, recalcTimestamp=False) as font:
        font.flavor = None
        font.save(original)
    source, expected = (list(column) for column in zip(*examples, strict=True))
    for value in source + expected:
        require(not re.search("[\u202a\u202b\u202c\n\f]", value), "unsupported fixture controls")
    # This last page has no adjudicated reading. Test repeated word copying
    # and require the display font to differ from an unmarked original.
    repeat = "الطالب الطالب"
    source.append(repeat)
    expected.append(repeat)
    reports = {}
    for variant in ("native", "source"):
        pixels = {}
        for role, font, lines in (("reference", original, expected), ("candidate", face, source)):
            path = directory / f"{variant}-{role}.pdf"
            result = subprocess.check_output([program, font, path, variant], input=json.dumps(lines).encode())
            pixels[role] = images(path, len(lines))
            if role == "candidate":
                raw = subprocess.check_output(["pdftotext", "-enc", "UTF-8", path, "-"]).decode()
                reports[variant] = dict(pdfkit=compare(source, json.loads(result)),
                                        poppler=compare(source, poppler_text(raw)))
        require(pixels["reference"][-1] != pixels["candidate"][-1], "unmarked control did not differ")
        reports[variant]["drawing"] = compare(pixels["reference"][:-1], pixels["candidate"][:-1])
    return reports


def main():
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("font", type=Path, help="Approved Kitab proof TTF")
    cli.add_argument("--sha256", required=True)
    cli.add_argument("--senses", action="store_true")
    cli.add_argument("--keep", type=Path, help="New private folder for rendered test pages and PDFs")
    args = cli.parse_args()
    require(digest(args.font) == args.sha256, "font identity mismatch")
    examples = prediction_examples(senses=args.senses)
    require(len(examples) == (115 if args.senses else 19), "incomplete PDF cases")
    examples += [(text, text) for text in ("بِتُّ", "Tashkeel 123", "بِتُّ، 123")]
    control = sha256(json.dumps(examples, ensure_ascii=False).encode()).hexdigest()
    if args.keep:
        args.keep.mkdir(parents=True, exist_ok=False, mode=0o700)
        results = exercise(args.keep.resolve(), args.font.resolve(), examples)
    else:
        with TemporaryDirectory() as scratch:
            results = exercise(Path(scratch), args.font.resolve(), examples)
    require(digest(args.font) == args.sha256, "font changed during PDF measurement")
    complete = all(not result["changed_pages"] for reader in results.values() for result in reader.values())
    print(json.dumps(dict(schema=1, font=args.sha256, base=digest(BASE), probe=digest(PROBE),
                          fixtures=control, samples=results, passed=complete), indent=2))
    raise SystemExit(0 if complete else 1)


if __name__ == "__main__":
    main()
