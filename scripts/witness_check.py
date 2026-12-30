"""Check the shipped witness bytes, loci and independently pinned numbered reference.

Run with uv run --no-project python -B scripts/witness_check.py. This offline check
does not update pins or certify the editorial analyses. Keep source review separate.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "ios/Resources"
SWIFT = (ROOT / "ios/Shared/ArabicWitness.swift").read_text(encoding="utf-8")
TRAINER = (ROOT / "scripts/train_context.py").read_text(encoding="utf-8")
WORDS = re.compile(r"[ء-غف-ي][ء-غف-يً-ْٰ]*")
MARKS = re.compile(r"[ً-ْٰ]")
# Separate from the resource so that shifting a valid range cannot change the test oracle.
LOCI = {
    "35:28": "يخشى الله من عباده العلماء",
    "21:3": "وأسروا النجوى الذين ظلموا",
    "1:4": "مالك يوم الدين",
    "bukhari.1": "إنما الأعمال بالنيات",
    "bukhari.54": "ولكل امرئ ما نوى",
    "muslim.2256a": "أشعر كلمة",
    "labid.muslim": "ما خلا الله",
    "labid.line": "وكل نعيم لا محالة زائل",
    "sibawayh.poetry": "وقلما وصال على",
    "ajurrum.opening": "الكلام هو اللفظ",
    "khaldun.society": "الإنسان مدني بالطبع",
    "maydani.2725": "ضيعت",
    "2:2": "لا ريب فيه",
    "2:25": "وعملوا الصالحات",
    "3:92": "لن تنالوا البر",
    "4:28": "وخلق الإنسان ضعيفا",
    "4:86": "فحيوا بأحسن منها",
    "12:4": "رأيت أحد عشر كوكبا",
    "12:8": "وأخوه أحب إلى أبينا منا ونحن عصبة إن أبانا",
    "49:10": "إنما المؤمنون إخوة",
    "55:19": "مرج البحرين يلتقيان",
    "94:6": "إن مع العسر يسرا",
    "95:4": "في أحسن تقويم",
    "112:3": "لم يلد ولم يولد",
    "mubarrad.exclamation": "ما أحسن زيدا",
}

ANALYSIS_SOURCES = {
    "2:2": "https://shamela.ws/book/22916/23",
    "2:25": "https://shamela.org/gen/92f1f531e8e6e49ef990c951e5c3fc5d_gen.pdf#page=39",
    "3:92": "https://shamela.ws/book/22916/759",
    "4:28": "https://shamela.ws/book/2163/764",
    "4:86": "https://shamela.ws/book/22916/1106",
    "12:4": "https://shamela.ws/book/9617/1558",
    "12:8": "https://shamela.ws/book/22916/2681",
    "49:10": "https://shamela.ws/book/2163/4950",
    "55:19": "https://shamela.ws/book/2163/5085",
    "94:6": "https://shamela.ws/book/2163/5675",
    "95:4": "https://shamela.ws/book/2163/5682",
    "112:3": "https://corpus.quran.com/wordmorphology.jsp?location=(112:3:4)"
}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def pin(source, name):
    matches = re.findall(rf'\b{name} = "([a-f0-9]{{64}})"', source)
    require(len(matches) == 1, f"missing or ambiguous pin {name}")
    return matches[0]


def verses(data):
    rows = [line for line in data.decode("utf-8-sig").splitlines() if line and line[0].isnumeric()]
    digest = hashlib.sha256("\n".join(rows).encode()).hexdigest()
    require(digest == pin(SWIFT, "verseSHA") == pin(TRAINER, "VERSE_SHA"), "numbered verse digest")
    result = {}
    for row in rows:
        chapter, number, text = row.split("|")
        if number == "1" and chapter not in ("1", "9"):
            heading = result["1:1"] + " "
            require(text.startswith(heading), "unexpected chapter heading")
            text = text.removeprefix(heading)
        result[f"{chapter}:{number}"] = text
    require(len(result) == len(rows) == 6236, "verse count")
    require(sum(len(WORDS.findall(t)) for t in result.values()) == 77800, "word count")
    require(WORDS.findall(result["35:28"])[9:13:3] == ["اللَّهَ", "الْعُلَمَاءُ"], "Fāṭir roles")
    return result


def validate(pack, quran):
    require(pack["version"] == 1, "pack version")
    entries = {note["id"]: note for note in pack["entries"]}
    require(len(entries) == len(pack["entries"]) and entries.keys() == LOCI.keys(), "coverage or duplicate")
    for key, note in entries.items():
        require(note["reference"].startswith("https://"), f"{key} locator")
        if key in ANALYSIS_SOURCES:
            require(note.get("analysisReference") == ANALYSIS_SOURCES[key], f"{key} analysis locator")
            require(all(note["analysisSource"][lang] for lang in ("ar", "en")), f"{key} analysis source")
        for field in ("source", "edition", "rule", "argument", "alternative"):
            if field != "alternative" or field in note:
                require(all(note[field][language].strip() for language in ("ar", "en")), f"{key} {field}")
        require(note["scope"] in {"regular", "poetic", "fixed", "disputed"}, f"{key} scope")
        require(bool(note.get("fullyMarked")) == key.startswith("bukhari."), f"{key} authority")
        if key in quran:
            require("text" not in note and note["reference"] == "https://tanzil.net/#" + key, f"{key} edition")
            text = quran[key]
        else:
            text = note["text"]
        start, end = note["locus"]
        words = WORDS.findall(text)
        require(0 <= start < end <= len(words), f"{key} span")
        require(MARKS.sub("", " ".join(words[start:end])) == LOCI[key], f"{key} locus")
    require(entries["sibawayh.poetry"]["scope"] == "poetic", "poetic licence")
    require(entries["maydani.2725"]["scope"] == "fixed", "fixed address")
    for key in ("labid.line", "sibawayh.poetry"):
        require(entries[key]["text"].count("\n") == 1, f"{key} hemistichs")
    line = MARKS.sub("", entries["labid.muslim"]["text"])
    require(entries["labid.line"]["text"].splitlines()[0] == line, "first hemistich")
    report = MARKS.sub("", entries["muslim.2256a"]["text"])
    require(report.replace("شىء", "شيء").endswith(line), "nested quotation")


def check(pack_bytes, verse_bytes):
    require(hashlib.sha256(pack_bytes).hexdigest() == pin(SWIFT, "packSHA"), "witness pack digest")
    quran = verses(verse_bytes)
    validate(json.loads(pack_bytes), quran)


def controls(pack_bytes, verse_bytes):
    quran = verses(verse_bytes)
    pack = json.loads(pack_bytes)
    pack["entries"][0]["locus"][0] += 1
    for label, probe in [
        ("witness pack digest", lambda: check(pack_bytes + b" ", verse_bytes)),
        ("numbered verse digest", lambda: check(pack_bytes, verse_bytes.replace(b"35|28|", b"35|29|", 1))),
        ("35:28 locus", lambda: validate(pack, quran)),
        ("coverage or duplicate", lambda: validate({"version": 1, "entries": []}, quran)),
    ]:
        try:
            probe()
        except ValueError as error:
            require(str(error) == label, f"unexpected failure for {label}: {error}")
        else:
            raise ValueError(f"accepted invalid fixture: {label}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verses", type=Path, default=RESOURCES / "tanzil-plain.txt")
    args = parser.parse_args()
    source = (RESOURCES / "Witnesses.json").read_bytes()
    reference = args.verses.read_bytes()
    check(source, reference)
    controls(source, reference)
    print(f"{len(LOCI)} loci, 6236 verses, 77800 words, 4 negative controls passed")
