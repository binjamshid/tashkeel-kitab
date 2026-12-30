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
FORMULAS = {
    "bukhari.1": "6ca0a24e03a75176e44158e18aad95eb3cbd5ac3ac1731b8f15866c44b2da6ec",
    "bukhari.54": "50fbe9725391ae035adfcda6def1acbe15aeb8561e702e0bb60eb0b989e2d8c6",
    "muslim.2256a": "7e6ca17f69e833d04c1fe85029dd961c176d5f6a85be8f5ee18d35bcbbc9251c",
}

LOCI = {
    "20:23": "آياتنا الكبرى",
    "4:164": "وكلم الله موسى تكليما",
    "48:1": "فتحنا لك فتحا مبينا",
    "69:14": "فدكتا دكة واحدة",
    "17:31": "خشية إملاق",
    "19:4": "واشتعل الرأس شيبا",
    "2:251": "ولولا دفع الله الناس بعضهم ببعض لفسدت الأرض",
    "22:40": "ولولا دفع الله الناس بعضهم ببعض لهدمت صوامع",
    "27:46": "لولا تستغفرون الله",
    "63:10": "فأصدق وأكن",
    "14:31": "قل لعبادي الذين آمنوا يقيموا الصلاة",
    "20:81": "ولا تطغوا فيه فيحل عليكم غضبي",
    "10:71": "فأجمعوا أمركم وشركاءكم",
    "4:43": "وأنتم سكارى",
    "65:7": "لينفق ذو سعة",
    "16:44": "لتبين للناس",
    "8:33": "وما كان الله ليعذبهم",
    "16:124": "وإن ربك ليحكم",
    "12:91": "تالله لقد آثرك الله",
    "1:1": "بسم الله الرحمن الرحيم",
    "1:2": "الحمد لله رب العالمين",
    "30:17": "فسبحان الله",
    "2:177": "والصابرين في البأساء",
    "4:70": "وكفى بالله عليما",
    "4:162": "والمقيمين الصلاة",
    "20:63": "إن هذان لساحران",
    "hisham.proximity": "هذا جحر ضب خرب",
    "jinni.name": "ومررت بحمزة وحمزة آخر",
    "aqil.light": "إن زيد لقائم",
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
    "2:17": "مثلهم كمثل الذي استوقد نارا",
    "2:21": "يا أيها الناس",
    "2:44": "أتأمرون الناس بالبر وتنسون أنفسكم",
    "2:216": "وعسى أن تكرهوا شيئا",
    "2:249": "كم من فئة قليلة غلبت فئة كثيرة",
    "3:7": "وما يعلم تأويله إلا الله والراسخون في العلم يقولون",
    "7:11": "فسجدوا إلا إبليس",
    "15:30": "فسجد الملائكة كلهم أجمعون",
    "15:99": "حتى يأتيك اليقين",
    "17:23": "وبالوالدين إحسانا",
    "18:29": "بئس الشراب",
    "19:38": "أسمع بهم وأبصر",
    "21:35": "كل نفس ذائقة الموت",
    "38:30": "نعم العبد",
    "98:1": "لم يكن الذين كفروا من أهل الكتاب والمشركين منفكين",
    "99:7": "فمن يعمل مثقال ذرة خيرا يره",
    "1:5": "إياك نعبد",
    "2:120": "ولن ترضى عنك اليهود",
    "3:144": "وما محمد إلا رسول",
    "12:31": "ما هذا بشرا",
    "36:39": "والقمر قدرناه منازل",
    "54:50": "وما أمرنا إلا واحدة",
    "58:2": "ما هن أمهاتهم",
    "84:1": "إذا السماء انشقت",
    "ibn.athir.ba": "ما زيد بقائم",
    "ibn.athir.resumption": "زيدا ضربته",
    "jawjari.defective": "جاء القاضي ومررت بالقاضي",
    "jawjari.alif": "هو يخشى ولن يخشى",
    "hisham.warning": "إياك والأسد",
    "2:133": "ما تعبدون من بعدي",
}

TRANSCRIPTS = {
    "hisham.proximity": "https://shamela.ws/book/6969/402",
    "jinni.name": "https://shamela.ws/book/6987/146",
    "aqil.light": "https://shamela.ws/book/9904/377",
    "ibn.athir.ba": "https://shamela.ws/book/17905/730",
    "ibn.athir.resumption": "https://shamela.ws/book/17905/307",
    "jawjari.defective": "https://shamela.ws/book/9134/200",
    "jawjari.alif": "https://shamela.ws/book/9134/200",
    "hisham.warning": "https://shamela.ws/book/11825/533",
}

ANALYSIS_SOURCES = {
    "20:23": "https://shamela.ws/book/86/1372",
    "4:164": "https://shamela.ws/book/22916/1231",
    "48:1": "https://shamela.ws/book/86/2237",
    "69:14": "https://shamela.ws/book/86/2502",
    "17:31": "https://shamela.ws/book/86/1247",
    "19:4": "https://shamela.ws/book/9617/2209",
    "2:251": "https://shamela.ws/book/9617/252",
    "22:40": "https://shamela.ws/book/9617/2588",
    "27:46": "https://shamela.ws/book/9617/3153",
    "63:10": "https://shamela.ws/book/9617/5099",
    "14:31": "https://shamela.ws/book/86/1143",
    "20:81": "https://shamela.ws/book/86/1392",
    "10:71": "https://shamela.ws/book/22916/2470",
    "4:43": "https://shamela.ws/book/2163/785",
    "65:7": "https://shamela.ws/book/86/2460",
    "16:44": "https://shamela.ws/book/2163/2670",
    "8:33": "https://shamela.ws/book/2163/1671",
    "16:124": "https://shamela.ws/book/22916/4816",
    "12:91": "https://shamela.ws/book/2163/2226",
    "1:1": "https://shamela.ws/book/22916/12",
    "1:2": "https://shamela.ws/book/2163/11",
    "30:17": "https://shamela.ws/book/86/1766",
    "2:177": "https://shamela.ws/book/86/135",
    "4:70": "https://shamela.ws/book/22916/1075",
    "4:162": "https://shamela.ws/book/2163/942",
    "20:63": "https://shamela.ws/book/2163/3020",
    "1:5": "https://shamela.ws/book/22916/17",
    "2:120": "https://shamela.ws/book/22916/240",
    "3:144": "https://shamela.ws/book/11825/269",
    "12:31": "https://shamela.ws/book/11825/267",
    "36:39": "https://shamela.ws/book/2163/4308",
    "54:50": "https://shamela.ws/book/11825/269",
    "58:2": "https://shamela.ws/book/11825/267",
    "84:1": "https://shamela.ws/book/2163/5580",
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
    "112:3": "https://corpus.quran.com/wordmorphology.jsp?location=(112:3:4)",
    "2:17": "https://shamela.ws/book/2163/38",
    "2:21": "https://shamela.ws/book/9617/32",
    "2:44": "https://shamela.ws/book/22916/109",
    "2:216": "https://shamela.ws/book/9617/219",
    "2:249": "https://shamela.ws/book/9617/250",
    "3:7": "https://shamela.ws/book/2163/455",
    "7:11": "https://shamela.ws/book/2163/1412",
    "15:30": "https://shamela.ws/book/9617/1791",
    "15:99": "https://shamela.ws/book/2163/2442",
    "17:23": "https://shamela.ws/book/9617/2009",
    "18:29": "https://shamela.ws/book/2163/2765",
    "19:38": "https://shamela.ws/book/9617/2242",
    "21:35": "https://shamela.ws/book/9617/2470",
    "38:30": "https://shamela.ws/book/9617/3949",
    "98:1": "https://shamela.ws/book/22916/5868",
    "99:7": "https://shamela.ws/book/22916/5876",
    "2:133": "https://shamela.ws/book/2163/188",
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
        if key in FORMULAS:
            lead = note.get("reportingFormula", "")
            require(hashlib.sha256(lead.encode()).hexdigest() == FORMULAS[key], f"{key} reporting formula")
        else:
            require("reportingFormula" not in note, "unexpected reporting formula")
        if key in TRANSCRIPTS:
            require(note["reference"] == TRANSCRIPTS[key], f"{key} transcription locator")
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
    require(entries["3:7"]["scope"] == "disputed" and entries["3:7"].get("alternative"),
            "3:7 competing analyses")
    for key in ("1:2", "1:5", "36:39", "ibn.athir.ba", "ibn.athir.resumption", "4:70", "4:162", "hisham.proximity", "10:71", "20:23"):
        require(entries[key]["scope"] == "disputed" and entries[key].get("alternative"),
                f"{key} competing analyses")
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
    mislinked = json.loads(pack_bytes)
    next(n for n in mislinked["entries"] if n["id"] == "19:38")["analysisReference"] = ANALYSIS_SOURCES["2:21"]
    erased = json.loads(pack_bytes)
    del next(n for n in erased["entries"] if n["id"] == "3:7")["alternative"]
    reassigned = json.loads(pack_bytes)
    next(n for n in reassigned["entries"] if n["id"] == "ibn.athir.ba")["reference"] = TRANSCRIPTS["hisham.warning"]
    one_reading = json.loads(pack_bytes)
    del next(n for n in one_reading["entries"] if n["id"] == "36:39")["alternative"]
    swapped = json.loads(pack_bytes)
    formulas = {n["id"]: n for n in swapped["entries"] if "reportingFormula" in n}
    formulas["bukhari.1"]["reportingFormula"] = formulas["bukhari.54"]["reportingFormula"]
    for label, probe in [
        ("bukhari.1 reporting formula", lambda: validate(swapped, quran)),
        ("ibn.athir.ba transcription locator", lambda: validate(reassigned, quran)),
        ("36:39 competing analyses", lambda: validate(one_reading, quran)),
        ("witness pack digest", lambda: check(pack_bytes + b" ", verse_bytes)),
        ("numbered verse digest", lambda: check(pack_bytes, verse_bytes.replace(b"35|28|", b"35|29|", 1))),
        ("35:28 locus", lambda: validate(pack, quran)),
        ("19:38 analysis locator", lambda: validate(mislinked, quran)),
        ("3:7 competing analyses", lambda: validate(erased, quran)),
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
    print(f"{len(LOCI)} loci, 6236 verses, 77800 words, 9 negative controls passed")
