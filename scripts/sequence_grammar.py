"""Additional Arabic agreement states shared by training and font compilation."""

from collections import defaultdict
from dataclasses import dataclass, replace
from functools import lru_cache
from hashlib import sha256
from pathlib import Path

from build_font import parse_word
from case_grammar import (
    ACC,
    ADJECTIVES,
    AGENTS,
    COMPLEMENT,
    DEFINITE,
    DOUBLED,
    GEN,
    GEN_INDEF,
    IMPERFECT,
    NOM,
    NOM_INDEF,
    OBJECT,
    RULES,
    Rule,
    Word,
    context_tag,
    lexicon,
)

SEQUENCE_SHA = sha256(Path(__file__).read_bytes()).hexdigest()

# The same spelling can be a verbal noun or a past-tense verb. Only apply
# a lexical reading in the presence of the corresponding grammatical cue.
HOMOGRAPHS = """
عَلِمَ عِلْم
فَهِمَ فَهْم
كَتَبَ كُتُب
شَرَحَ شَرْح
دَرَسَ دَرْس
حَكَمَ حُكْم
حَفِظَ حِفْظ
ذَكَرَ ذِكْر
قَصَدَ قَصْد
وَضَعَ وَضْع
حَمَلَ حَمْل
عَمِلَ عَمَل
جَمَعَ جَمْع
طَلَبَ طَلَب
بَحَثَ بَحْث
نَقَلَ نَقْل
عَرَضَ عَرْض
ضَرَبَ ضَرْب
فَتَحَ فَتْح
رَسَمَ رَسْم
رَفَعَ رَفْع
مَنَعَ مَنْع
قَطَعَ قَطْع
وَصَفَ وَصْف
سَمِعَ سَمْع
فَرَضَ فَرْض
نَصَرَ نَصْر
وَعَدَ وَعْد
صَبَرَ صَبْر
عَدَلَ عَدْل
شَكَرَ شُكْر
أَخَذَ أَخْذ
رَكِبَ رَكْب
خَلَقَ خَلْق
نَشَرَ نَشْر
"""
MORE_VERBS = """
افْتَتَحَ أَغْلَقَ كَرَّمَ نَسَبَ أَصْدَرَ حَرَّكَ أَسَّسَ تَفَقَّدَ شَيَّدَ دَوَّنَ اسْتَقْبَلَ أَجْرَى نَاقَشَ أَنْهَى اعْتَمَدَ تَنَاوَلَ
حَرَّرَ صَحَّحَ اسْتَعْرَضَ أَدْرَكَ رَأَى وَجَّهَ نَشَرَ أَكَّدَ رَاجَعَ
اسْتَدَلَّ اقْتَرَحَ صَاغَ اخْتَارَ ابْتَكَرَ بَنَى وَثَّقَ صَنَّفَ تَرَكَ
تَلَقَّى احْتَرَمَ طَوَّرَ أَنْشَأَ زَارَ تَرْجَمَ أَحْضَرَ زَرَعَ بَاعَ
اسْتَطَاعَ أَخْرَجَ جَرَّبَ أَخْبَرَ اسْتَعَادَ تَسَلَّمَ رَبِحَ
اشْتَرَى قَرَّرَ نَظَّمَ رَتَّبَ فَحَصَ سَاقَ صَنَعَ تَعَلَّمَ وَازَنَ ابْتَدَأَ عَالَجَ
اقْتَضَى أَفَادَ حَلَّلَ عَقَدَ تَأَمَّلَ اعْتَبَرَ قَسَّمَ
أَطْلَقَ رَجَّحَ فَصَّلَ عَمَّمَ اسْتَخْلَصَ
"""
QUALITIES = """
نافع نافعة مهم مهمة دقيق دقيقة كثير كثيرة قليل قليلة ثقيل ثقيلة قوي قوية
شديد شديدة ممتع ممتعة بارز بارزة مستقيم مستقيمة صريح صريحة مذكور مذكورة
أخرى مختلف مختلفة صحيحة صحيح عميق عميقة واضح واضحة جديد جديدة مرتفع مرتفعة
مشهور مشهورة معتبر معتبرة قصير قصيرة مفيد مفيدة جائز جائزة لازم لازمة
جليل جليلة مشترك مشتركة ثانية سهل سهلة يسير يسيرة ثابت ثابتة محتمل محتملة
مستقل مستقلة متين متينة متفاوت متفاوتة أساسي أساسية متعدد متعددة جميل جميلة
مناسب مناسبة ناجح ناجحة باهر باهرة كبير كبيرة مفصل مفصلة معقد معقدة
سعيد سعيدة متأخر متأخرة رفيع رفيعة ممتدة متباينة
ناضج ناضجة خفيف خفيفة مخلص مخلصة متقن متقنة مسؤول مسؤولة جريء جريئة
غني غنية ذكي ذكية مبتكر مبتكرة أمين أمينة سليم سليمة
لذيذ لذيذة شاق شاقة مسموع مسموعة مرضي مرضية مميز مميزة كامل تام تامة
مخصوص مخصوصة مفرد مفردة مبتدئ مبتدئة ممتنع ممتنعة معاصر معاصرة
"""
ACTORS = """
الأطفال الرجال الطلاب التلاميذ العمال العلماء الفقهاء القراء
المتعلم الخطيب المؤلف المجلس الجمهور الفريق الشهود الناس
القوم المشرف الخبير التاجر القارئ اللاعب الضيف التلميذ الحارس
"""
NOUNS = """
قلم درب مقعد طابق قمة شرع مجلس أستاذ رئيس عميد مؤلف أهل رأي دليل جواب
أحوال تطبيقات فوائد أمثلة دلائل استعمال أقوال دلالات أحكام مواضع صيغ جوانب
تصور تفسير استدلال احتمال معنى معاني منهج مقصد استقراء تحرير تحديد فهم بيان
دعوى مدلول موضوع مقارنة حجة شروط شرط تحقق اعتبار نصوص طرق أثر ضوابط قاعدة
مالك مبنى اجتماع وضع أصل باب صدر صاحب خير أمر خبر معرفة لفظ أوجه نوع
صفحات مدخل طريق مضمون وجه أفعال أمور علوم ألفاظ مواقف قضايا أسماء
إنسان شخص رجل امرأة بشر جار فرد شيء مجلد فصول أيام أعوام أشهر سنوات
كتاب موقف لسان درس شهر ساعة فعل مثال جزء عمل
"""
# These forms distinguish a sound plural or dual from ordinary ن-final nouns.
REGULAR_PLURALS = """
معلم طالب مهندس باحث موظف حاضر كاتب طبيب مصل مسافر قارئ عالم عامل متعلم
فائز محاضر متحدث مؤمن مسلم مهاجر متسابق مستمع زائر صحفي مختص مشرف
"""

# Limit mood rules to known indicative stems with a stable final consonant.
# Weak and doubled verbs and the five verbs require different realizations.
SOUND_INTRANSITIVE = """
يجلس يذهب يخرج ينجح ينزل يسافر يرتفع ينطلق يستيقظ يبتسم يتكلم
يتقدم يتأخر يختلف ينظر ينتقل ينتشر يجتهد يلعب يعمل
"""


def number_forms():
    # Bare ـين can be dual or plural. Keep its role, but leave the vowel
    # open. A feminine dual has a distinctive ت before the sign letter.
    for stem in sorted(set(REGULAR_PLURALS.split()) | set(AGENTS.split())):
        if stem == "مصل":
            yield "المصلون", ACC
            yield "المصلين", ""
            continue
        for ending, mark in (("ان", GEN), ("ون", ACC), ("ين", ""), ("تان", GEN), ("تين", GEN)):
            yield "ال" + stem + ending, mark


# Case is pronounced before attached pronouns. The possessive forms below
# have regular stems (including ـة becoming ـت) and need no letter changes.
POSSESSIVE_STEMS = """
كتاب قلم منزل بيت درس اسم رأي علم بحث مشكلة مسألة دليل قاعدة عمل جواب كلام
حجة طريقة فكرة أصل مثال نص حكم عبارة موضوع مسار صورة قصة نتيجة دراسة رسالة
مدرسة حياة سؤال وجه قول حق أهل سبب قصد حكاية غاية حال مال نقل
وقت قرار موضع مرض عهد موقف تفسير تطبيق دلالة حالة صحبة صيغة أستاذ طالب
أثر صوت أمثلة وجهة مجال دفتر هدف فعل صفة مذهب مصلحة قضية معلم
رغبة مشروع خبر فصل قدرة عائلة صديق ورقة لغة
"""


def pairs():
    for row in HOMOGRAPHS.strip().splitlines():
        verb, noun = row.split()
        form, marks = parse_word(verb)
        spelling, noun_marks = parse_word(noun)
        if form != spelling:
            raise ValueError("Inconsistent homograph spelling")
        yield form, marks, noun_marks


def lexical_context(kind):
    """A shortened copula still licenses the same neighboring word readings."""
    return context_tag("kana" if kind == "short_copula" else kind)


def vocabulary(governors):
    words = lexicon(governors)

    def add(kind, forms, *, linked=False):
        for w in forms.split():
            old = words.get(w)
            entry = Word(kind, bool(old and old.doubled), w.endswith("ات"))
            words[w] = entry
            if linked:
                for prefix in "وف":
                    words[prefix + w] = entry

    for w in NOUNS.split():
        if w[-1] not in "اوىي" and words.get(w, Word("other")).kind == "other":
            add("noun", w)
    for w in QUALITIES.split():
        if w != "أخرى":
            add("indef_adj", w)
            add("adj", "ال" + w)
    add("agent", ACTORS)
    add("inflected_plural", " ".join(form for form, _ in number_forms()))
    add(
        "verb",
        "وصل نجح تقدم انصرف تحدث خرج بدا شاع اختلف يبقى تتضح يسقط ينطبق يستند يستفاد يعترض يتأثر يذهب ينص يقتصر تبين أكدته يؤيده أورده ذكره كتبه قرأه نقله رواه",
        linked=True,
    )
    add(
        "transitive",
        "يفتتح يختتم يستقبل يشتري يزور ينشر يقرأ يكتب يبين يدرس يعالج يناقش يتضمن يقتضي يتطلب يحقق يستلزم يحدد يصدر يطبق يحرر تدعم تحمل تدرس تتناول تناقش تكتب تعالج",
        linked=True,
    )
    for reading in MORE_VERBS.split():
        form, _ = parse_word(reading)
        if words.get(form, Word("other")).kind not in {"verbal_noun", "object_verb", "verb"}:
            add("transitive", form, linked=True)
    for form, _, _ in pairs():
        add("verbal_noun", form)
    add("pronoun", "إنما كأنما أما", linked=True)
    add("relative", "الذي التي الذين اللاتي اللواتي")
    add("negator", "غير")
    add(
        "verb",
        "تتباين تختلف تكثر ترد تتفرع يتوقف ينبني يترتب تكفي يبطل يظهر تكمن تتعلق يرجع ترجع تستند تتوقف تقضي ثبت انتقل",
        linked=True,
    )
    add("transitive", "ينقل يفيد يوجب يأخذ يسوق يترجم يختبر يتابع يطرح يحمل يرى دلل يعين", linked=True)
    add("noun", "رأي لفظ وجه معلم")
    add("weak_noun", "القاضي المحامي الراعي الساعي الداعي الوالي الداني الجاني المنادي الراوي الهادي")
    add("weak_plural", "الليالي المعاني المباني الأراضي المساعي النواحي النوادي الأغاني المراعي المجاري")
    add("absolute", "كل جميع معظم سائر بعض غالب غالبية")
    add(
        "verb",
        "تقدم تشرق أشرقت تهطل تجري تكتمل يتبين ظهر يستفاد يصلح نزل جاء يكثر تنتشر تنمو يسافر تشترك رجح",
        linked=True,
    )
    add(
        "transitive",
        "يفترض يستعمل تشمل تعتمد يضرب يناقش يعرض يشرح يسند أصدر يحترم يقرر يوضح يكتشف يشمل يكتب تتناول تقرأ أرسل",
        linked=True,
    )
    add(
        "object_verb",
        "أعرف أدرس أكتب أسمع أحب أتناول أذكر ألاحظ نقدر تناولنا اكتشفوا يلعبون يحملون يتحدثون يذهبون يلزمهم أريد",
        linked=True,
    )
    add("particle", "من", linked=True)
    add("patronymic", "ابن وابن فابن")
    add("name", "زيد بكر خالد محمد عبيد سالم عباس مالك محمود")
    add("declarative", "ذاته شأنه رأيه قوله وجهه عمله اسمه معناه حكمه قراره كتابه موقفه هدفه كلامه أثره حقه")
    add("verb_result", "اجتهد فاز أصاب نجح خسر استفاد سهر وجده ناله أدركه أخطأ أفلح وصل تعلم فهمه أتقن")
    add(
        "feminine_verb",
        "أرسلت كتبت قرأت شرحت شاهدت رسمت تناولت درست أخذت حملت فتحت ساعدت أنجزت سألت زارت أغلقت راجعت",
        linked=True,
    )
    add("preposition", "في على إلى عند لدى تحت فوق بين وراء بعد قبل أمام", linked=True)
    add(
        "object_verb",
        "درستها نناقش أراجع راجعنا قرأنا درسنا شاهدنا نعرض ننقل نبحث ندرس نريد نورد نختبر أكرمت قابلت شكرت أعطيت أريد رأيت زرت ساعدت عرفنا",
        linked=True,
    )
    add(
        "feminine",
        "قصة رسالة قاعدة مقالة فقرة كلمة صورة حجة مراجعة دراسة دلالة تجربة ملاحظة عبارة مسألة مسابقة ورقة رواية هدية شجرة قصيدة سيارة وثيقة مذكرة محاضرة نصيحة جائزة فكرة لوحة تفاحة قضية زهرة كرة حقيبة رحلة حديقة محكمة شركة سفينة",
    )
    # Attested plural forms on the diptote patterns, never a guess from
    # medial alif alone. Keep these in step with ArabicInflection.swift.
    restricted = """
        أساليب مسائل مباحث مناهج قواعد مواضع فوائد دلائل
        مساجد مدارس مصابيح مفاتيح مكاتب حدائق رسائل منازل دراهم دنانير شوارع مقاعد تماثيل
        مصانع مدائن ملاعب مواقع مواعيد مشاريع مراكز منابر مطارح معاهد متاحف صحائف
        مطالب مبادئ
    """
    add("restricted_plural", restricted)
    for spelling in restricted.split():
        for prefix in "بلك":
            add("attached_restricted", prefix + spelling, linked=True)
    add("short_copula", "يكن تكن أكن نكن")
    add("source_noun", "أثر فهم قصد بحث حكم جمع علم ذكر طلب حفظ وضع عمل شرح")
    add("preposition", "خلال دون مع", linked=True)
    add("heading", "فصل مقدمة خاتمة تمهيد")
    add("noun", "فصول أصول إنسان رجل ولد قلم جار")
    add("comparative", "أكثر")
    add("jussive", "لم", linked=True)
    add("subjunctive", "لن كي لكي", linked=True)
    add("subordinate", "أن", linked=True)
    for kind, stems in (
        ("sound_transitive", [parse_word(w)[0] for w in IMPERFECT.split()] + ["يتعلم"]),
        ("sound_verb", SOUND_INTRANSITIVE.split()),
    ):
        for stem in stems:
            if stem != "يعيد":  # hollow, jussive يعد
                add(kind, stem + " ت" + stem[1:])
    for form, entry in list(words.items()):
        if entry.kind == "indef_adj" and form.endswith("ة"):
            add("feminine_adj", form)
        if entry.kind == "indef_adj" and entry.plural_at:
            add("plural_adj", form)
        if entry.kind == "diptote" and words.get(form[1:]) != entry:
            for prefix in "بلك":
                add("attached_diptote", prefix + form, linked=True)
    return words


# A second predicate distinguishes a conditional مَنْ from the preposition
# مِنْ in front of an ambiguous nominal form. Match a complete object between
# them. Without that evidence retain the ordinary nominal analysis.
CONDITIONAL_PATTERN = (
    ("particle",),
    ("source_noun", "verbal_noun"),
    ("definite", "patient", "other"),
    ("verb_result",),
)
CONDITIONAL_TAGS = (Word("conditional"), Word("object_verb"))


def resolve_conditionals(tags):
    for i in range(len(tags) - len(CONDITIONAL_PATTERN) + 1):
        if all(tags[i + j].kind in kinds for j, kinds in enumerate(CONDITIONAL_PATTERN)):
            tags[i : i + len(CONDITIONAL_TAGS)] = CONDITIONAL_TAGS


# Expand a class in inherited rules so the new subtypes still participate
# in the original agreement decisions unless a narrower rule matches first.
def expand(group):
    aliases = {
        "preposition": "prep",
        "feminine": "noun",
        "absolute": "noun",
        "relative": "fixed",
        "restricted_plural": "noun",
        "source_noun": "verbal_noun",
        "negator": "noun",
        "particle": "prep",
        "verb_result": "verb",
        "feminine_verb": "ambiguous_t",
        "patronymic": "noun",
    }
    return " ".join([group] + [key for key, original in aliases.items() if original in group.split()])


@dataclass(frozen=True)
class ExtendedRule(Rule):
    # Some decisions depend on what follows a potentially ambiguous word.
    next_kind: str = ""


def agreement_rules():
    direct = OBJECT + " implied_subject trans_complement feminine_verb"
    # Keep the verb's valency as the left state, even when the next
    # word's article changes the surface sukūn to a connecting kasra.
    mood = []
    for kind, state in (("sound_transitive", "transitive"), ("sound_verb", "verb")):
        mood.extend([
            Rule("jussive", kind, DEFINITE + " inflected_plural weak_noun weak_plural relative", state, GEN),
            Rule("jussive", kind, "", state, "ْ"),
            Rule("subjunctive subordinate", kind, "", state, ACC),
        ])
    new = mood + [
        Rule("jussive", "short_copula", DEFINITE + " inflected_plural weak_noun weak_plural relative", "kana", GEN),
        Rule("jussive", "short_copula", "", "kana", "ْ"),
        Rule("*", "attached_diptote", "", "genitive", ACC),
        Rule("*", "attached_restricted", COMPLEMENT, "compound_genitive", GEN),
        Rule("*", "attached_restricted", "indef_adj", "genitive_indef", ACC),
        Rule("*", "attached_restricted", "", "genitive", ACC),
        Rule("prep preposition particle", "restricted_plural", COMPLEMENT, "compound_genitive", GEN),
        Rule("prep preposition particle", "restricted_plural", "indef_adj", "genitive_indef", ACC),
        Rule("prep preposition particle", "restricted_plural", "", "genitive", ACC),
        Rule("genitive_indef", "feminine_adj", "", "genitive_indef", GEN_INDEF),
        Rule("compound_genitive compound_object compound_subject", "diptote", "", "genitive", ACC),
        Rule("kana_subject", "feminine feminine_adj noun", COMPLEMENT, "compound_object", ACC),
        Rule("kana_subject", "plural_adj", "", "indef_acc", GEN_INDEF),
        Rule("kana_subject", "feminine_adj feminine", "", "indef_acc", "ً"),
        # A final vowel is audible on a definite منقوص only in the accusative.
        Rule(direct, "weak_noun weak_plural", "", "object", ACC),
        Rule("inna", "weak_noun weak_plural", "", "inna_subject", ACC),
        Rule("transitive verbal_noun source_noun", "weak_plural", "", "object", ACC),
        Rule("conditional", "object_verb", "", "implied_subject", ACC),
        Rule(
            "relative relative_subject", "source_noun verbal_noun", "definite patient", "implied_subject", ACC
        ),
        # A fronted adverb or a relative clause can separate a noun from
        # its predicate. Explicit agreement beats a lexical default.
        Rule("verb nom_cue", "patronymic", "name diptote", "subject", NOM),
        Rule("prep preposition particle", "patronymic", "name diptote", "genitive", GEN),
        Rule("verb verb_result transitive", "absolute", "noun source_noun", "quantifier", NOM),
        Rule("quantifier", "noun", "source_noun", "nested_quantifier", GEN),
        Rule("nested_quantifier", "source_noun", "", "bare_complement", GEN_INDEF),
        Rule("genitive", "verbal_noun source_noun", "indef_adj", "subject", NOM_INDEF),
        Rule("genitive topic_complement", "number", "noun", "counted", NOM),
        Rule("counted", "noun", "", "genitive_indef", GEN_INDEF),
        Rule("demo_acc demo_nom", "feminine", "indef_adj", "predicate", NOM_INDEF),
        Rule("subject inna_subject inna_complement", "negator", "", "compound_subject", NOM),
        Rule(
            "topic_prep fronted_prep",
            "noun heading feminine source_noun verbal_noun",
            COMPLEMENT,
            "compound_genitive",
            GEN,
        ),
        Rule("predicate object inna_complement", "transitive", "", "implied_subject"),
        Rule("compound_genitive", "source_noun", COMPLEMENT, "compound_genitive", GEN),
        Rule("implied_subject", "noun feminine source_noun absolute", COMPLEMENT, "compound_object", ACC),
        Rule("topic_complement", "verbal_noun", "indef_adj", "predicate", NOM_INDEF),
        Rule("genitive", "adj", "", "genitive", GEN),
        Rule("inna", "noun feminine", "feminine noun restricted_plural", "compound_inna", ACC),
        Rule("compound_inna compound_subject", "restricted_plural", COMPLEMENT, "compound_genitive", GEN),
        ExtendedRule("*", "inna", "source_noun verbal_noun", "inna", "َّ", "patient definite adj"),
        Rule("inna", "preposition", "", "fronted_prep"),
        Rule("genitive attached_prep", "negator", DEFINITE, "compound_genitive", GEN),
        Rule("subject trans_subject", "negator", DEFINITE, "compound_subject", NOM),
        Rule("object inna_subject", "negator", DEFINITE, "compound_object", ACC),
        Rule("transitive source_noun verbal_noun", "weak_noun", "", "trans_subject"),
        Rule("verb", "weak_noun", "", "subject"),
        Rule("verb nom_cue pronoun", "source_noun", COMPLEMENT, "compound_subject", NOM),
        Rule("subject", "preposition", "", "topic_prep"),
        Rule("topic_prep", "demo", "", "topic_demo"),
        Rule("topic_demo topic_prep", DEFINITE, "", "topic_complement", GEN),
        Rule("prep preposition", "absolute", "noun source_noun", "quantifier", GEN),
        Rule("inna", "absolute", "noun source_noun", "quantifier", ACC),
        Rule("quantifier", "noun source_noun", "indef_adj", "bare_complement", GEN_INDEF),
        Rule("quantifier", "noun source_noun", COMPLEMENT, "compound_genitive", GEN),
        Rule("topic_complement", "source_noun", "indef_adj", "predicate", NOM_INDEF),
        Rule("demo", "noun", "noun", "compound_subject", NOM),
        Rule("compound_subject compound_inna", "noun feminine", COMPLEMENT, "compound_genitive", GEN),
        Rule("subject inna_subject", "relative", "", "relative_subject"),
        Rule("relative_subject", "verb", "", "relative_end"),
        Rule("relative_end", "indef_adj", "", "predicate", NOM_INDEF),
        Rule("inna", "attached_prep", "", "fronted_end"),
        Rule("fronted_end", "adj", "", "fronted_end", GEN),
        Rule("fronted_end fronted_demo", "restricted_plural", "indef_adj", "deferred", ACC),
        Rule("transitive verbal_noun source_noun", "inflected_plural", "", "trans_subject"),
        Rule("verb", "inflected_plural", "", "subject"),
        Rule("prep preposition", "inflected_plural", "", "genitive"),
        Rule("trans_subject object_verb", "inflected_plural", "", "object"),
        Rule("inna", "inflected_plural", "", "inna_subject"),
        Rule("fronted_prep", "demo", "", "fronted_demo"),
        Rule("fronted_prep", DEFINITE, "", "fronted_end", GEN),
        Rule("fronted_demo", DEFINITE, "", "fronted_end", GEN),
        Rule("fronted_demo fronted_end", "feminine", "indef_adj", "deferred", "ً"),
        Rule("deferred", "indef_adj", "", "deferred", "ً"),
        Rule("prep preposition", "verbal_noun", COMPLEMENT, "compound_genitive", GEN),
        Rule("inna", "verbal_noun", COMPLEMENT, "compound_inna", ACC),
        Rule("demo subject inna_subject inna_complement", "verbal_noun", "indef_adj", "predicate", NOM_INDEF),
        Rule(
            "implied_subject trans_complement",
            "absolute noun verbal_noun feminine restricted_plural source_noun",
            COMPLEMENT,
            "compound_object",
            ACC,
        ),
        Rule(direct, "feminine", "indef_adj", "indef_acc", "ً"),
        Rule("indef_acc", "indef_adj", "", "indef_acc", "ً"),
        Rule("topic_complement", "indef_adj", "", "predicate", NOM_INDEF),
        Rule("verb", "noun", "verbal_noun source_noun", "bare_construct", NOM),
        Rule("bare_construct", "verbal_noun source_noun", "indef_adj", "bare_complement", GEN_INDEF),
        Rule("bare_complement", "indef_adj", "", "predicate", NOM_INDEF),
        Rule("subject inna_subject inna_complement", "transitive", "", "implied_subject"),
        Rule("genitive", "coordinated", "adj", "genitive", GEN),
        Rule(
            "compound_genitive compound_subject compound_object",
            "verbal_noun",
            COMPLEMENT,
            "compound_genitive",
            GEN,
        ),
        Rule("demo subject inna_subject inna_complement", "source_noun", "indef_adj", "predicate", NOM_INDEF),
    ]
    original = [
        replace(r, left=expand(r.left), current=expand(r.current), right=expand(r.right)) for r in RULES
    ]
    openings = [
        Rule("^", DEFINITE, "object_verb inna", "subject", NOM),
        Rule("^", "declarative", "indef_adj", "subject"),
        Rule("^", "inflected_plural", "object_verb verb transitive", "subject"),
        Rule("^", "agent female", "inflected_plural", "subject", NOM),
        Rule("^", DEFINITE, "relative", "subject", NOM),
        Rule("^", "absolute", "noun source_noun", "quantifier", NOM),
        Rule("^", "source_noun", "definite adj", "topic_construct", NOM),
        ExtendedRule("^", "noun feminine", "noun", "compound_subject", NOM, DEFINITE),
    ]
    # Retain existing agreement for the new lexical subtypes. Expansion
    # also applies to the sequence-specific rules and their lookahead.
    def include_subtypes(group):
        types = group.split()
        for child, parent in (
            ("sound_transitive", "transitive"),
            ("sound_verb", "verb"),
            ("short_copula", "kana"),
            ("subordinate", "inna"),
            ("feminine_adj", "indef_adj"),
            ("plural_adj", "indef_adj"),
        ):
            if parent in types:
                types.append(child)
        return " ".join(types)

    rules = new + [r for r in original if r.left != "^"] + openings + [r for r in original if r.left == "^"]
    return tuple(
        ExtendedRule(
            include_subtypes(r.left),
            include_subtypes(r.current),
            include_subtypes(r.right),
            r.state,
            r.vowel,
            include_subtypes(getattr(r, "next_kind", "")),
        )
        for r in rules
    )


def lexical_readings():
    for form, mark in number_forms():
        if mark:
            yield form, "", "", [(len(form) - 1, mark)]
    # The alif is orthographic support, never the carrier. Restrict this
    # reading to recognized stems after a nominal head or an object cue.
    stems = set(ADJECTIVES.split()) | set(QUALITIES.split()) | set(AGENTS.split())
    stems.update("كتاب قلم درس بيت بحث باب جواب سؤال فصل نص تقرير".split())
    for stem in sorted(stems):
        if stem.endswith(("ة", "ى", "ا", "اء", "ات")):
            continue
        for cue in ("agent", "female", "al", "object_verb", "feminine_verb", "name", "inflected_plural"):
            yield stem + "ا", ":" + cue, "", [(len(stem) - 1, "ًّ" if stem in DOUBLED else "ً")]
    for duration in ("الليالي", "ليالي"):
        for verb in ("سهر", "سهروا", "سهرنا", "سهرت", "قضى", "قضينا", "قضيت", "أمضى", "أمضينا", "أمضيت"):
            yield duration, verb, "", [(len(duration) - 1, ACC)]
    for form, active, nominal in pairs():
        yield form, ":conditional", "", list(enumerate(active))
        yield form, ":relative", "", list(enumerate(active))
        yield form, "", ":agent", list(enumerate(active))
        for cue in ("prep", "preposition", "demo", "inna", "attached_prep", "noun"):
            yield form, ":" + cue, "", list(enumerate(nominal[:-1]))
        yield form, "", ":weak_noun", list(enumerate(active))
        for particle in ("قد", "وقد", "لقد"):
            yield form, particle, "", list(enumerate(active))
    for reading in MORE_VERBS.split():
        form, marks = parse_word(reading)
        for prefix in ("", "و", "ف"):
            yield prefix + form, "", ":agent", list(enumerate(marks, len(prefix)))
    for verb in (
        "حضر",
        "زار",
        "قال",
        "رأى",
        "رأيت",
        "شرح",
        "أفتى",
        "أجاب",
        "أشار",
        "كتب",
        "ذكر",
        "بين",
        "أوضح",
    ):
        yield "العالم", verb, "", [(4, GEN)]
    for following in ("اللغة", "الفقه", "النحو", "الحديث", "الأصول", "الصرف", "البلاغة", "الكلام"):
        yield "علم", "", following, [(0, GEN), (1, "ْ")]
    for word in ("العام", "الخاص"):
        yield word, "بين", "", [(len(word) - 1, "ِّ")]
    for word in ("والعام", "والخاص"):
        for previous in ("العام", "الخاص", "المطلق", "المقيد"):
            if word[1:] != previous:
                yield word, "بين " + previous, "", [(len(word) - 1, "ِّ")]
    for prefix in ("", "و", "ف"):
        for tag in ("verb", "verb_result", "transitive", "object_verb", "sound_transitive", "sound_verb"):
            yield prefix + "من", "", ":" + tag, [(len(prefix), "َ")]
    for particle in ("إنما", "وإنما", "فإنما"):
        yield particle, "", ":al", [(len(particle) - 3, "َّ")]
    plural_stems = {stem + "ات" for stem in AGENTS.split()}
    for noun in sorted(set(POSSESSIVE_STEMS.split()) | plural_stems):
        stem = noun.removesuffix("ة") + "ت" if noun.endswith("ة") else noun
        for suffix in ("ه", "ها", "ك", "هم", "نا"):
            for tag, case in (
                ("preposition", GEN),
                ("prep", GEN),
                ("particle", GEN),
                ("demo", NOM),
                ("verb", NOM),
                ("verb_result", NOM),
                ("kana", NOM),
                ("object_verb", ACC),
                ("ambiguous_t", ACC),
                ("feminine_verb", ACC),
                ("inna", ACC),
            ):
                if case == ACC and stem in plural_stems:
                    case = GEN
                mark = "ّ" + case if stem in DOUBLED else case
                changes = [(len(stem) - 1, mark)]
                if suffix in ("ه", "هم"):
                    changes.append((len(stem), GEN if case == GEN else NOM))
                yield stem + suffix, ":" + tag, "", changes
    for following in ("علماء", "اللغة", "الحديث", "الفقه", "نحو", "بلاغة", "كبير", "مشهور", "جليل"):
        yield "عالم", "", following, [(2, GEN)]
    for form in ("قال", "ذكر", "كان", "روى", "حدثنا", "أخبرنا", "صرح", "يرى", "يقول"):
        yield "ابن", form, "", [(2, NOM)]
    for following in ("الحكم", "للحكم", "بالعدل", "الخصمين"):
        yield "القاضي", "", following, [(4, GEN)]
    for root in ("يكتب", "يدرس", "يلعب", "يعمل", "يتعلم", "يشرح", "يقرؤون", "يذهب"):
        plural = root + "ون" if not root.endswith("ون") else root
        yield plural, "", ":al", [(len(plural) - 1, ACC)]


@lru_cache(maxsize=1)
def transitions():
    by_pair = defaultdict(list)
    for rule in agreement_rules():
        for current in rule.current.split():
            for left in rule.left.split():
                by_pair[left, current].append(
                    (rule.right.split(), getattr(rule, "next_kind", "").split(), rule)
                )
    return by_pair


def sequence_endings(tags):
    state = "^"
    for i, word in enumerate(tags):
        following = tags[i + 1].kind if i + 1 < len(tags) else None
        later = tags[i + 2].kind if i + 2 < len(tags) else None
        table = transitions()
        for allowed, extra, rule in (*table.get(("*", word.kind), ()), *table.get((state, word.kind), ())):
            if (not allowed or following in allowed) and (not extra or later in extra):
                state = rule.state
                yield word.ending(rule.vowel)
                break
        else:
            state = word.kind
            yield ""


def index_sequence(sequence):
    # Keep the serialized model free of duplicate tables. Only the trainer
    # needs random lookup by its input sequence to calculate verse safeguards.
    roles = {(tuple(left), tag, tuple(right)): vowel for left, tag, right, vowel in sequence["roles"]}
    lex = {(word, left, right): diff for word, left, right, diff in sequence["readings"]}
    return sequence["labels"], sequence["coarse"], roles, lex


def sequence_candidates(tokens, index):
    labels, coarse, roles, lex = index
    signals = [labels.get(w, 0) for w in tokens]
    for i, word in enumerate(tokens):
        current = signals[i]
        left = signals[max(0, i - 2) : i]
        right = signals[i + 1 : i + 2]
        changes = []
        for a in range(len(left) + 1):
            for b in range(len(right) + 1):
                key = (tuple(left[len(left) - a :]), current, tuple(right[:b]))
                if key in roles:
                    changes.append((len(word) - 1, roles[key]))
        l = coarse[left[-1]] if left else 0
        r = coarse[right[0]] if right else 0
        for key in ((word, l, r), (word, l, 0), (word, 0, r), (word, 0, 0)):
            changes.extend(lex.get(key, ()))
        yield changes
