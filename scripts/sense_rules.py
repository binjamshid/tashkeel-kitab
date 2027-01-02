"""Prepare a separate sequence model with bounded editorial readings.

Run once on a validated training output. Pass the resulting JSON to both
port_font.py and export_workshop.py as their --case-model. No new label IDs,
grammar changes or runtime dependencies are needed.
"""

import argparse
import json
from pathlib import Path

from build_font import parse_word
from case_grammar import ACC, GEN, NOM
from port_font import ROOT, decode_case_model, load_case_model
from sequence_grammar import index_sequence, lexical_readings, vocabulary
from train_context import protect_verses, verse_rows

# One sense per row. A verb may be adjacent to its argument or separated
# from it by one compatible, definite human subject. A bare subject alone
# never selects a reading. Use small inventories: the font expands each
# combination to a literal glyph backtrack, even for shared articles.
PEOPLE = "الرجل الطفل الطالب الحارس الجندي القائد اللاعب"
READERS = "الطالب التلميذ الشاعر المعلم الأستاذ الكاتب القارئ الخطيب"
PAYERS = "الرجل التاجر المدين المقترض المواطن العميل"
FRAMES = (
    ("الْعَلَم", "رفع يرفع أحرق حرق يحرق نكس ينكس", PEOPLE, ACC),
    ("الْعَلَم", "رفعت أحرقت", "الفتاة الطالبة المرأة", ACC),
    ("بِالْعَلَم", "لوح يلوح", PEOPLE, GEN),
    ("بِالْعَلَم", "لوحت تلوح", "الفتاة الطالبة المرأة", GEN),
    ("الْعِلْم", "طلب يطلب تعلم يتعلم", READERS, ACC),
    ("الشِّعْر", "أنشد ينشد قرأ يقرأ كتب يكتب حفظ يحفظ", READERS, ACC),
    ("الشَّعْر", "مشط يمشط غسل يغسل صفف يصفف", "الحلاق الرجل الطفل الأب", ACC),
    ("الشَّعْر", "مشطت تمشط غسلت تغسل صففت تصفف", "الأم الفتاة المرأة البنت", ACC),
    ("الدَّيْن", "سدد يسدد قضى يقضي", PAYERS, ACC),
    ("الْمُلْك", "ورث يرث تولى يتولى", "الأمير الابن الوارث", ACC),
)

# Other nearby evidence. In particular رفع and طلب can both be verbal
# nouns, and the spelling of a verb need not distinguish active/passive.
# Resolve the stem independently of case unless the construction fixes it.
CUES = (
    ("الْعَلَم", "رفرف يرفرف", NOM),
    ("الْعَلَم", "رفعنا رفعوا أحرقنا أحرقوا إحراق تنكيس", ""),
    ("بِالْعَلَم", "لوحنا لوحوا يلوحون", GEN),
    ("الْعِلْم", "طالب طلاب طلبة تحصيل اكتساب تدريس تعليم طلبت طلبنا", ""),
    ("الشِّعْر", "إنشاد إلقاء قراءة كتابة بحور أوزان أنشدت أنشدنا قرأت قرأنا", ""),
    ("الشَّعْر", "تمشيط تصفيف تساقط بصيلات صبغة شامبو مشطنا", ""),
    ("الْمَلِك", "جلس حضر وصل قال خاطب استقبل قابل قابلت زرت", ""),
    ("الْمُلْك", "مقاليد توارث", ""),
    ("الدَّيْن", "سداد تسديد استيفاء انقضاء قضاء سددت سددنا سددوا", ""),
    ("الدِّين", "تعاليم أصول عقائد شعائر اعتناق", ""),
)

# Preceding a diagnostic adjective or predicate also licenses a stem,
# irrespective of whether the noun is a topic, object or complement.
FOLLOWING = (
    ("الْعَلَم", "يرفرف الوطني المرفوع"),
    ("الْعِلْم", "النافع الشرعي التجريبي"),
    ("الشِّعْر", "الجاهلي العمودي الموزون"),
    ("الشَّعْر", "المجعد المصبوغ المستعار"),
    ("الْمَلِك", "العادل المتوج"),
    ("الْمُلْك", "العضوض"),
    ("الدَّيْن", "المستحق المؤجل"),
    ("الدِّين", "الإسلامي الحنيف"),
)


def sense_readings():
    # Only lock the two distinguishing consonants. Include an empty mark on
    # the long ya of الدِّين to prevent a later learned sukun turning it into
    # a diphthong. The article, prefix and any supplied marks remain native.
    def reading(template, left, ending, right=""):
        word, marks = parse_word(template)
        changes = list(enumerate(marks[-3:-1], len(word) - 3))
        if ending:
            changes.append((len(word) - 1, ending))
        return word, left, right, changes

    for template, cues in FOLLOWING:
        for cue in cues.split():
            yield reading(template, "", "", cue)
    for prefix in ("", "و", "ف"):
        for template, verbs, subjects, ending in FRAMES:
            for verb in verbs.split():
                cue = prefix + verb
                # Limit long conjunction variants in the same GSUB bucket.
                if not prefix or verb in {"رفع", "أحرق", "لوح", "طلب", "أنشد", "مشط", "سدد"}:
                    for subject in subjects.split():
                        yield reading(template, cue + " " + subject, ending)
                # With no subject these can instead mean removal of
                # knowledge, or a king inheriting or assuming office.
                if verb not in {"رفع", "ورث", "يرث", "تولى", "يتولى"}:
                    yield reading(template, cue, GEN if ending == GEN else "")
        for template, cues, ending in CUES:
            for cue in cues.split():
                yield reading(template, prefix + cue, ending)
        for verb in ("لَوَّحَ", "يُلَوِّح", "تُلَوِّح"):
            word, marks = parse_word(verb)
            # Keep imperfect mood open, including after لم and لن.
            length = len(word) if word == "لوح" else len(word) - 1
            yield prefix + word, "", "بالعلم", list(enumerate(marks[:length], len(prefix)))


def with_senses(model, verses):
    """Add exact changes after manual and grammatical locks, before backoff."""
    if "sequence" not in model:
        raise ValueError("Expected a trained sequence model")
    if "sense_version" in model:
        raise ValueError("Sense readings already applied")
    sequence = model["sequence"]
    # apply_words uses the first matching entry per directional pass. Carry
    # through other learned positions even if a new context is more specific.
    prior = {}
    for word, left, right, diff in model["changes"]:
        prior.setdefault((word, left, right), diff)
    overlay = []
    for word, left, right, changes in sense_readings():
        fallback = word, left.rpartition(" ")[2], right
        merged = dict(prior.get((word, left, right), prior.get(fallback, ())))
        merged.update(changes)
        overlay.append((word, left, right, sorted(merged.items())))
    combined = overlay + model["changes"]
    # Keep all the original guard inputs. The guard simulator recognizes
    # one exact word on either side and two words on the left only.
    evidence = combined + sequence["phrases"] + list(lexical_readings())
    guards = protect_verses(
        verses, vocabulary(model["governors"]), evidence, sequence=index_sequence(sequence)
    )
    locked = {(w, left, right): dict(diff) for w, left, right, diff in guards}
    for word, left, right, diff in model["guards"]:
        current = locked.get((word, left, right), {})
        if any(current.get(i) != mark for i, mark in diff):
            raise ValueError("Regenerated verse guards lost a previous lock")
    return {**model, "changes": combined, "guards": guards, "sense_version": 1}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    model = load_case_model(args.model)
    result = with_senses(model, verse_rows(ROOT / "ios/Resources/tanzil-plain.txt"))
    data = json.dumps(result, ensure_ascii=False, separators=(",", ":")).encode()
    decode_case_model(data)
    with args.output.open("xb") as output:
        output.write(data)
    print(f'Added {len(result["changes"]) - len(model["changes"])} readings, '
          f'checked {len(result["guards"])} verse guards')


if __name__ == "__main__":
    main()
