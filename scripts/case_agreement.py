"""Frozen public diagnostic for the agreement of a written ending with its analysis.

Use the three JSONL inputs from Mohamed Awadalla's irab-tashkeel-pilot.
The Quran split adapts MASAQ v5 by Majdi Sawalha et al. Report each
register separately. This diagnostic does not certify independent review.
"""
from argparse import ArgumentParser
from collections import Counter
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

from offline_host import GUARD
from quality_data import decode, digest, require
from swift_language import resources

ROOT = Path(__file__).resolve().parents[1]
REVISION = "4c2736f98632dcc62a4e4bd334664fbec8e5a31d"
# SHA-256, sentences, eligible targets, upstream exclusions, overt vowels.
INPUTS = {
    "pilot": ("1031a73a682356813d8ccfaec400670dcb14bc1a8348865db5a40c6867cdfa58", 40, 121, 0, 109),
    "classical": ("e55a0799cde70a6199e603bfe2e90790bfeef214e72f237c341042f48daef94a", 38, 143, 0, 123),
    "quran_v1": ("249c3fd90405550db97501a2b66dd4d6052bfe186b7155fc9d1f58d1aec434d9", 200, 586, 14, 586),
}
CASES = {"مرفوع": "marfu", "منصوب": "mansub", "مجرور": "majrur", "مجزوم": "majzum"}
SIGNS = {"الضمة": "damma", "الفتحة": "fatha", "الكسرة": "kasra", "السكون": "sukun",
         "الألف": "alif", "الواو": "waw", "الياء": "ya", "حذف النون": "hadhf_nun",
         "ثبوت النون": "thubut_nun", "حذف حرف العلة": "hadhf_illa"}
VOWELS = dict(zip("ًٌٍَُِْ", ("fatha", "fatha", "damma", "damma", "kasra", "kasra", "sukun"), strict=True))
MARKS = set(VOWELS) | set("ّٰ")


def observed_sign(label):
    if "المقدرة" in label or "المقدّرة" in label:
        return "muqaddara"
    return SIGNS.get(label.removesuffix(" الظاهرة"))


def role_family(label):
    for stem in ("مفعول به", "فعل مضارع", "مبتدأ", "ظرف"):
        if label.startswith(stem + " "):
            return stem
    for first in ("اسم", "خبر"):
        for group, names in (("إن", ("إن", "أن", "كأن", "لكن", "ليت", "لعل")),
                             ("كان", ("كان", "كانت", "ليس", "ليست", "أصبح", "صار", "أضحى", "أمسى", "بات", "ظل"))):
            if any(label == f"{first} {name}" for name in names):
                return f"{first} {group} وأخواتها"
    return label


def validate(item, output):
    tokens = item["text"].split(" ")
    require(len(tokens) == len(output) > 0, "changed number of words")
    offset = 0
    for raw, word in zip(tokens, output, strict=True):
        require(raw and word["offset"] == offset and len(word["marks"]) == len(raw), "token offset mismatch")
        for cluster in word["marks"]:
            require(set(cluster) <= MARKS and len(set(cluster)) == len(cluster)
                    and len(set(cluster) & VOWELS.keys()) <= 1 and not set("ّْ") <= set(cluster),
                    "invalid output cluster")
        offset += len(raw.encode("utf-16-le")) // 2 + 1
    seen = set()
    for target in item["targets"]:
        i = target["i"]
        require(type(i) is int and 0 <= i < len(tokens) and tokens[i] == target["word"] and i not in seen,
                "missing, duplicate or wrong target")
        seen.add(i)
        if not target.get("skip"):
            require(0 <= target["suffix_len"] < len(tokens[i]), "bad suffix length")


def inspect_target(target, word):
    state = CASES.get(word["state"]) == target["case"]
    sign = observed_sign(word["sign"]) == target["sign"]
    role = role_family(word["role"]) in target["roles"]
    observation = dict(case=state, sign=sign, role=role, case_and_sign=state and sign,
                       review=word["review"], conflict=word["conflict"], protected=word["protected"])
    # These are shared-source diagnostics, never credit toward a parser hit.
    if ref := word.get("reference"):
        require(word["protected"], "unprotected input acquired reference labels")
        status = {"NOMINATIVE": "marfu", "ACCUSATIVE": "mansub", "GENITIVE": "majrur",
                  "IND": "marfu", "SUBJUNCTIVE": "mansub", "JUSSIVE": "majzum"}
        marker = {"KASRA": "kasra", "FATHA": "fatha", "FATHA_DIPTOTE": "fatha",
                  "DHAMMA": "damma", "SUKUN": "sukun", "YAA": "ya", "WAW": "waw",
                  "ALIF": "alif", "DEL_NUN": "hadhf_nun", "NUN": "thubut_nun", "DEL_VOWEL": "hadhf_illa"}
        observation.update(reference_present=True, reference_review=ref["needsReview"],
                           reference_case_and_sign=status.get(ref["mode"]) == target["case"]
                           and marker.get(ref["sign"]) == target["sign"])
    if target["sign_type"] != "haraka":
        return observation
    raw, marks = target["word"], word["marks"]
    carrier = len(raw) - 1 - target["suffix_len"]
    # A written support alif bears no independent case. Admit either
    # typographic position for the tanwin but check the consonant's index.
    support = not target["suffix_len"] and raw.endswith("ا") and len(raw) > 1
    if support and (target["gold_tanwin"] or "ً" in marks[-1] or "ً" in marks[-2]):
        carrier -= 1
    cluster = marks[carrier]
    if support and "ً" in marks[-1]:
        cluster = marks[-1]
    mark = next((v for c, v in VOWELS.items() if c in cluster), None)
    linking = target["before_wasl"] and target["sign"] == "sukun"
    written = (mark == target["gold_mark"]) or (linking and mark in ("kasra", "sukun"))
    exact = written and (target.get("tanwin_any", False) or
                         bool(set(cluster) & set("ًٌٍ")) == target["gold_tanwin"])
    situated = word.get("carrier") == carrier
    aligned = exact and situated and role and state and sign and not word["conflict"]
    observation.update(mark=written, with_tanwin=exact, carrier=situated, consistent=aligned,
                       vowel_without_analysis=written and not (state and sign),
                       analysis_without_vowel=state and sign and not written,
                       unflagged_consistent=aligned and not word["review"])
    return observation


def summarize(items, outputs):
    require(len(items) == len(outputs) > 0 and len({item["id"] for item in items}) == len(items),
            "missing or duplicate sentence")
    counts, signs = Counter(), Counter()
    excluded = total = 0
    for item, output in zip(items, outputs, strict=True):
        validate(item, output)
        for target in item["targets"]:
            if target.get("skip"):
                excluded += 1
                continue
            total += 1
            signs[target["sign_type"]] += 1
            counts.update(inspect_target(target, output[target["i"]]))
    return dict(sentences=len(items), eligible=total, excluded=excluded, marked=signs["haraka"],
                signs=dict(signs), hits=dict(counts))


def evaluate(root, reader):
    reports = {}
    for name, (identity, *expected) in INPUTS.items():
        path = root / (name + ".jsonl")
        require(digest(path) == identity, f"{name} source changed")
        items = [decode(row) for row in path.read_text(encoding="utf-8").splitlines()]
        payload = "".join(item["text"] + "\n" for item in items)
        out = subprocess.run([*GUARD, reader, ROOT / "dist/TashkeelKitab.ttf"], check=True,
                             encoding="utf-8", input=payload, stdout=subprocess.PIPE)
        result = summarize(items, [decode(line) for line in out.stdout.splitlines()])
        require([result[k] for k in ("sentences", "eligible", "excluded", "marked")] == expected,
                "unexpected target counts")
        require(digest(path) == identity, "source changed during evaluation")
        reports[name] = result
    return dict(schema=1, revision=REVISION, reader=digest(reader), registers=reports,
                scope="Public diagnostics, not blind. Includes lookup and unreviewed labels. No training or release use.")


def main():
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("data", type=Path)
    cli.add_argument("--stage", type=Path, default=ROOT)
    args = cli.parse_args()
    ios = args.stage.resolve() / "ios"
    shared = ios / "Shared"
    with TemporaryDirectory() as scratch:
        reader = Path(scratch) / "reader"
        resources(ios, reader.parent)
        subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-Xcc", "-DACCELERATE_NEW_LAPACK",
                        "-whole-module-optimization", *sorted(shared.glob("Arabic*.swift")),
                        shared / "EngineGlyph.swift", shared / "TashkeelEngine.swift",
                        Path(__file__).with_name("measure_agreement.swift"), "-o", reader], check=True)
        print(json.dumps(evaluate(args.data, reader), indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
