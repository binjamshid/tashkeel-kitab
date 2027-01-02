"""Exercise real OT containers locally. Temporary fixtures use the bundled OFL face."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory

from fontTools.fontBuilder import FontBuilder
from fontTools.ttLib import TTCollection, TTFont
from fontTools.cffLib.CFFToCFF2 import convertCFFToCFF2
from fontTools.pens.t2CharStringPen import T2CharStringPen

from port_font import ROOT, port_font
from workshop import inspect_file

BASE = ROOT / "base/Kitab-Regular.woff2"


def make_fixtures(directory):
    with TTFont(BASE) as f:
        f.flavor, f.flavorData = None, None
        f.save(directory / "input.ttf")
        f.flavor = "woff"
        f.save(directory / "input.woff")
        f.flavor = None
        glyphs = f.getGlyphSet()
        charstrings = {}
        for name in f.getGlyphOrder():
            pen = T2CharStringPen(f["hmtx"][name][0], glyphs)
            glyphs[name].draw(pen)
            charstrings[name] = pen.getCharString()
        for table in ("glyf", "loca", "fpgm", "prep", "cvt ", "gasp", "hdmx", "LTSH", "VDMX"):
            if table in f:
                del f[table]
        f.sfntVersion = "OTTO"
        f["maxp"].tableVersion = 0x00005000
        b = FontBuilder(font=f)
        b.setupCFF("Proof-Regular", {"FullName": "Proof Regular", "FamilyName": "Proof",
                                     "Weight": "Regular"}, charstrings, {})
        f.save(directory / "cff.otf")
    with TTFont(directory / "cff.otf") as f:
        convertCFFToCFF2(f)
        f.save(directory / "cff2.otf")
    for ext, names in [("ttc", ("input.ttf", "input.ttf")), ("otc", ("cff.otf", "cff2.otf"))]:
        collection = TTCollection()
        collection.fonts = [TTFont(directory / name) for name in names]
        collection.save(directory / f"input.{ext}")
        collection.close()


def qualify(formats):
    with TemporaryDirectory() as scratch:
        directory = Path(scratch)
        make_fixtures(directory)
        for name in ("input.ttf", "input.woff", "input.ttc", "input.otc", "cff.otf", "cff2.otf"):
            source = directory / name
            info = inspect_file(source)
            count = 2 if source.suffix in {".ttc", ".otc"} else 1
            if len(info["faces"]) != count or any(f["issues"] for f in info["faces"]):
                raise ValueError(f"Incompatible {name}: {[f['issues'] for f in info['faces']]}")
            print(name, "preflight", [f["outline"] for f in info["faces"]], flush=True)
            if name in formats:
                paths = port_font(source, "Offline Proof", directory / (name + "-out"), face=count - 1,
                                  formats=("desktop",), source_sha=info["sha256"])
                if not paths or inspect_file(source)["sha256"] != info["sha256"]:
                    raise ValueError("missing conversion or changed input")
                print(name, "compiled and verified", flush=True)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--compile", nargs="+", default=[],
                   choices=["input.ttf", "input.woff", "input.ttc", "input.otc", "cff.otf", "cff2.otf"])
    qualify(p.parse_args().compile)
