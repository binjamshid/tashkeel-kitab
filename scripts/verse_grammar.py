"""Build or verify the separate offline MASAQ v5 label index. No network access.

Source and adaptation credits live in ios/Resources/MASAQ-LICENSE.txt.
Do not export words, translations, inferred links or benchmark answers.
"""
from argparse import ArgumentParser
from collections import Counter
import csv
from hashlib import sha256
from itertools import groupby
import json
from pathlib import Path
import re

from quality_data import decode, digest, require
from witness_check import MARKS, WORDS, RESOURCES, SWIFT, pin, verses

PACK = RESOURCES / "VerseGrammar.json"
LABELS = Path(__file__).with_name("verse_labels.tsv")
SOURCE = "777d0cc8f24f4c17d07ad83a522056fe7ebd5c83dbbae86161f1fdc95aaca900"
EDITION = pin(SWIFT, "verseSHA")
# Entries are identified by source ID, not the shared Word_No used for
# adjacent vocatives and names. Do not apply a general spelling fold.
SPLITS = {3305: "2:181", 22734: "8:6", 32745: "13:37"}
WITHHOLD = {14236: ("5:31", "ويلتا", "ويلتى"), 36602: ("17:32", "الزنا", "الزنى"),
            60197: ("39:56", "حسرتا", "حسرتى")}
ALIASES = {
    "": "", "None": "", "OTHER": "", "CONDITION_PART": "COND", "DET": "DEF_ART",
    "FUTUR_PART": "FUTURE_PART", "FUT_PART": "FUTURE_PART", "INF_ANNUL_PART": "SUBOR_ANN_CONJ",
    "INTERROG": "PART_INTERROG", "INTERROG_PART": "PART_INTERROG", "JUSSIVE_PART": "PART_JUSSIVE",
    "NSUFF_FEM_PL": "FPL", "NSUFF_FEM_SG": "FEM",
}
FIELD_NAMES = ("part", "morph", "role", "mode", "sign", "form", "construct", "phrase", "function")


def glossary():
    with LABELS.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t", strict=True))
    labels = {row["code"]: {"ar": row["ar"], "en": row["en"]} for row in rows}
    require(len(labels) == len(rows) and all(k and t["ar"] and t["en"] and
            not re.search("[a-zA-Z]", t["ar"]) for k, t in labels.items()), "invalid reference glossary")
    return labels


def category(tag):
    if tag in ALIASES:
        return ALIASES[tag]
    if tag.startswith(("NSUFF_MASC_DU_", "NSUFF_FEM_DU_")):
        return "DUAL"
    if tag.startswith("NSUFF_MASC_PL_"):
        return "MPL"
    if tag.startswith("CASE_"):
        return "ENDING"
    if re.fullmatch("IV[123][A-Z]+", tag):
        return "IMPERF_PREF"
    if tag.startswith(("IVSUFF_SUBJ:", "PVSUFF_SUBJ:", "CVSUFF_SUBJ:")):
        return "SUBJ_PRON"
    if tag.startswith(("IVSUFF_DO:", "PVSUFF_DO:")):
        return "OBJ_PRON"
    for base in ("PRON", "POSS_PRON", "DEM_PRON"):
        if tag.startswith(base + "_"):
            return base
    return tag


def descriptor(row):
    form, mode, tag = row["Invariable_Declinable"], row["Case_Mood"], row["Morph_Tag"]
    if mode in ("NOMINATIVE", "ACCUSATIVE", "GENITIVE", "JUSSIVE"):
        if form and form != "DECLN":
            mode = "LOCAL_" + mode
        elif tag in ("IV", "IV_PASS") or row["Syntactic_Role"] in ("IV", "IV_COP", "IV_PASS"):
            mode = {"ACCUSATIVE": "SUBJUNCTIVE", "NOMINATIVE": "IND"}.get(mode, mode)
    return (row["Morph_Type"], category(tag), row["Syntactic_Role"], mode,
            row["Case_Mood_Marker"], form, "CONSTRUCT" if row["Possessive_Construct"] == "CONSTRUCT" else "",
            row["Phrase"], row["Phrasal_Function"])


def grouped(rows):
    for expected, (source, values) in enumerate(groupby(rows, key=lambda r: int(r["ID"])), 1):
        require(source == expected, "out-of-order source ID")
        data = list(values)
        ids = {(f"{int(r['Sura_No'])}:{int(r['Verse_No'])}", r["Without_Diacritics"]) for r in data}
        require(len(ids) == 1, "mixed source ID")
        verse, token = ids.pop()
        yield source, verse, token, data


def align(verse, targets, groups):
    n = 0
    for identifier, locator, spelling, pieces in groups:
        require(verse == locator and n < len(targets), "wrong source position")
        if identifier in SPLITS:
            parts = [piece["Segmented_Word"] for piece in pieces]
            require(SPLITS[identifier] == verse and parts == ["بعد", "ما"] == targets[n:n+2]
                    and "".join(parts) == spelling, "unverified split")
            for piece in pieces:
                yield identifier, [piece]
            n += 2
        else:
            if identifier in WITHHOLD:
                require((verse, spelling, targets[n]) == WITHHOLD[identifier], "changed orthographic exception")
                yield 0, []
            else:
                require(spelling == targets[n], f"misaligned source {identifier}")
                yield identifier, pieces
            n += 1
    require(n == len(targets), "incomplete source alignment")


def build(path):
    require(digest(path) == SOURCE, "source checksum mismatch")
    chapter = verses((RESOURCES / "tanzil-plain.txt").read_bytes())
    terms = glossary()
    desc, signatures, output = {}, {(): 0}, {}
    raw = count = 0
    with path.open(encoding="utf-8-sig", newline="") as stream:
        for key, group in groupby(grouped(csv.DictReader(stream, strict=True)), key=lambda g: g[1]):
            require(key in chapter and key not in output, "unexpected verse key")
            entries = list(group)
            raw += sum(len(t[3]) for t in entries)
            count += len(entries)
            require(all(sum(p["Morph_Type"] == "Stem" for p in t[3]) == 1 for t in entries),
                    "expected one stem per source ID")
            words = [MARKS.sub("", token) for token in WORDS.findall(chapter[key])]
            positions = []
            for identifier, pieces in align(key, words, entries):
                signature = []
                for piece in pieces:
                    atom = descriptor(piece)
                    require(all(not t or t in terms for t in atom), f"unknown label {set(atom) - terms.keys()}")
                    signature.append(desc.setdefault(atom, len(desc)))
                positions.extend([identifier, signatures.setdefault(tuple(signature), len(signatures))])
            output[key] = positions
    require((raw, count) == (157676, 77797) and digest(path) == SOURCE, "changed source inventory")
    data = dict(version=1, dataset=SOURCE, edition=EDITION, glossary=terms, verses=output,
                parts=[dict(zip(FIELD_NAMES, columns, strict=True)) for columns in desc], entries=list(signatures))
    return (json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode()


def validate(data):
    edition = verses((RESOURCES / "tanzil-plain.txt").read_bytes())
    require(data["version"] == 1 and data["dataset"] == SOURCE and data["edition"] == EDITION,
            "wrong source edition")
    labels, parts, entries = data["glossary"], data["parts"], data["entries"]
    require(labels == glossary() and entries[0] == [] and data["verses"].keys() == edition.keys(),
            "incomplete reference index")
    for part in parts:
        require(set(part.keys()) == set(FIELD_NAMES) and all(v == "" or v in labels for v in part.values()),
                "missing label")
    for i, item in enumerate(entries):
        require((i == 0 or item) and all(type(k) is int and 0 <= k < len(parts) for k in item),
                "bad descriptor index")
    ids, missing = Counter(), []
    expected = 1
    for key, text in edition.items():
        row = data["verses"][key]
        require(len(row) == 2 * len(WORDS.findall(text)), "wrong number of occurrences")
        for i in range(0, len(row), 2):
            n, entry = row[i:i+2]
            require(type(n) is type(entry) is int and 0 <= entry < len(entries), "wrong word entry")
            if expected in WITHHOLD:
                require(n == entry == 0 and WITHHOLD[expected][0] == key, "unexpected withheld spelling")
                missing.append(expected)
            else:
                require(n == expected and entry > 0, "wrong reference offset")
                ids[n] += 1
                if SPLITS.get(n) == key and ids[n] == 1:
                    continue
            expected += 1
    require(expected == 77798 and set(missing) == WITHHOLD.keys() and sum(ids.values()) == 77797,
            "source coverage differs")
    return dict(verses=len(edition), positions=sum(ids.values())+len(missing), assigned=sum(ids.values()),
                unmatched=len(missing), split_words=sum(n == 2 for n in ids.values()), labels=len(labels),
                parts=len(parts), readings=len(entries)-1)


def check(raw):
    swift = (RESOURCES.parent / "Shared/ArabicVerseGrammar.swift").read_text(encoding="utf-8")
    require(sha256(raw).hexdigest() == pin(swift, "referenceSHA"), "pack checksum mismatch")
    return validate(decode(raw.decode("utf-8")))


def main():
    p = ArgumentParser(description=__doc__)
    p.add_argument("--source", type=Path)
    p.add_argument("--write", type=Path, help="Write a new candidate without replacing any file")
    args = p.parse_args()
    if args.write:
        require(args.source, "a source is required")
        raw = build(args.source)
        print(validate(decode(raw.decode("utf-8"))))
        with args.write.open("xb") as output:
            output.write(raw)
        print(sha256(raw).hexdigest())
    else:
        raw = PACK.read_bytes()
        print(check(raw))
        if args.source:
            require(raw == build(args.source), "rebuild differs from the pinned label pack")


if __name__ == "__main__":
    main()
