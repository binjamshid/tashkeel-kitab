"""Build a standalone, non-networked specimen from a checked Kitab Bayan web proof."""
from argparse import ArgumentParser
from base64 import b64encode
from hashlib import sha256
from html import escape
from pathlib import Path

from quality_data import decode, digest, require

ROOT = Path(__file__).resolve().parents[1]
PLAIN_SHA = "5a567554f823e7f46ffff2591472772242b873677e52755d069d3c351278289c"


def generate(path, expected):
    base = ROOT / "base/Kitab-Regular.woff2"
    require(digest(base) == PLAIN_SHA, "Different source face")
    require(path.name == "KitabBayan-Regular.woff2" and 0 < path.stat().st_size <= 32 * 1024 * 1024,
            "Expected a local Kitab Bayan WOFF2 proof")
    receipt = decode(path.with_suffix(".json").read_text(encoding="utf-8"))
    raw = path.read_bytes()
    observed = sha256(raw).hexdigest()
    checks = receipt["checks"][path.name]
    require(raw[:4] == b"wOF2" and type(receipt["schema"]) is int and receipt["schema"] == 1
            and receipt["family"] == "Kitab Bayan"
            and receipt["source_sha256"] == PLAIN_SHA and receipt["outcome"] == "verified"
            and type(checks["predictions"]) is int and checks["predictions"] >= 230
            and type(checks["native"]) is int and checks["native"] >= 8
            and receipt["outputs"][path.name] == observed == expected, "Unverified font proof")
    page = Path(__file__).with_name("font_trial.html").read_text(encoding="utf-8")
    require(page.count("<script>") == 1 and page.count("</script>") == 1, "Unexpected trial scripts")
    script = page.split("<script>")[1].split("</script>")[0]
    notices = "\n\n".join((ROOT / notice).read_text(encoding="utf-8") for notice in
                          ["LICENSE", "ios/Resources/OFL.txt", "ios/Resources/ArabicScorer-LICENSE.txt"])
    for key, value in {
        "__SCRIPT_HASH__": b64encode(sha256(script.encode()).digest()).decode(),
        "__PLAIN__": b64encode(base.read_bytes()).decode(),
        "__BAYAN__": b64encode(raw).decode(),
        "__NOTICES__": escape(notices),
    }.items():
        require(page.count(key) == 1, f"Missing or duplicated template field {key}")
        page = page.replace(key, value)
    return page.encode("utf-8")


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("font", type=Path)
    cli.add_argument("--sha256", required=True)
    cli.add_argument("--output", type=Path, required=True)
    args = cli.parse_args()
    data = generate(args.font, args.sha256)
    with args.output.open("xb") as handle:
        handle.write(data)
    print(f"{args.output.name} {len(data)} bytes. SHA-256 {sha256(data).hexdigest()}")
