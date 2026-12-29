"""Local word classes and agreement rules for Arabic case endings.

Each rule reads the resolved role to the left and the lexical class to the
right. The same transitions drive the reference simulation and the GSUB pass.
"""

from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path

from build_font import SYN_PREPS, parse_word

# A trained file contains verse guards computed with these specific rules.
# Reusing it with a different grammar can change protected readings.
GRAMMAR_SHA = sha256(Path(__file__).read_bytes()).hexdigest()
SOURCE_SHA = "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37"

NOM, ACC, GEN = "ُ", "َ", "ِ"
NOM_INDEF, GEN_INDEF = "ٌ", "ٍ"
SHADDA = "ّ"


@dataclass(frozen=True)
class Word:
    kind: str
    doubled: bool = False
    plural_at: bool = False

    def ending(self, mark):
        if self.plural_at and mark == ACC:
            mark = GEN
        return SHADDA + mark if self.doubled and mark else mark


# The category of the verb determines what can follow its subject.
TRANSITIVE = """
قرأ درس فتح أغلق شاهد سمع شرب أكل حضر التقط
ركب زرع حصد صنع شيد بنى زار رتب نظف اقتنى كسر دقق تفحص
سجل أعاد قدم طرح وضع اختار اشترى باع تلقى سأل استقبل
ألقى رأى أعد أرسل سلم أنهى أكمل أتم أنجز اختبر عبر اجتاز
أكرم قابل شكر ساعد أحب احترم كرم كافأ ناقش تابع أجرى أحرز
تناول حدد أوضح عرف أضاف استعرض استخرج عد أقر
أعرب رصد ضبط نظم أثبت نفى أكد استنتج استنبط قسم قارن استعمل استخدم حلل طبق خصص
قرر اقترح راقب تتبع يقرأ يكتب يشرح يفهم يتعلم يدرس يحفظ يراجع
يفتح يغلق يحمل يرسم يشاهد يسمع يشرب يأكل يأخذ يزرع يصنع يبني يزور
يرتب يغسل ينظف يقتني يكسر يعلم يختار يشتري يبيع يتلقى يطلب يسأل
يقدم يعرض يكمل ينجز يقطع يختبر يكرم يقابل يشكر يساعد يحب يحترم يجد
يصف يناقش يتابع يتناول يبحث يحدد يذكر يبين يوضح يعرف يضيف يستعرض
يؤكد يستنتج يستنبط يقسم يقارن يستعمل يستخدم يحلل يطبق يتتبع
تقرأ تكتب تشرح تفهم تدرس تحفظ تراجع تفتح تحمل ترسم تشاهد
"""
INTRANSITIVE = """
جاء عاد خرج ذهب جلس قام وصل وقف نجح نام سافر سار ظهر غاب طلع
أقبل ابتسم انطلق استيقظ اجتمع قعد فاز رجع تأخر سقط ارتفع
مات عاش بقي مضى هطل أشرق غرب انتهى بدأ حدث انتشر اشتهر ابتعد اقترب
صعد نزل ركض جرى مر استقر نهض تكلم وقع أشار قال أجاب صاح نطق
صرح ذكره رواه أخرجه نقله قاله أخبره استدل اختلف صح ثبت وجب لزم
بطل جاز تبين اتضح دل ورد تقدم يتعلق يتضح يشير يدل يختلف يجوز
يصح يلزم يظهر يجب يتبين يرد يقال يحصل يثبت يخرج يذهب ينجح يتم
ينام يعود يأتي يحضر يجلس يقف يصل يمشي يبقى يسير يسافر يرتفع ينزل
تأتي تجلس تذهب تحضر تنام تنجح تقف تعود تصل ينبغي يترتب ينشأ تندرج يندرج
يتداخل تتداخل يتداخله تتداخله تترتب ينتج ينتشر ترتبط
"""
WITH_SUBJECT = """
رأيت زرت أحببت اشتريت بعت أتممت أعطيت أريد رأينا
شاهدنا قرأنا كتبنا زرنا وجدنا سمعنا نريد نقرأ نكتب نحب ندرس نراجع
نعرف نذكر نتناول نبين نلاحظ نستعرض نرى نعد نطلب نقدم نناقش
قرؤوا قرأوا أكلوا كتبوا اشتروا شاهدوا سمعوا وجدوا راجعوا حفظوا
انظر اقرأ اكتب افتح خذ احفظ اشرح اذكر انقل يحبون يكتبون يقرؤون
"""
BARE_NOUNS = """
كتاب باب بيت فصل طالب طالبة معلم معلمة تلميذ تلميذة مدير مديرة
أستاذ أخ ابن بنت ولد رجل صاحب رئيس عضو قائد عامل موظف طبيب كاتب باحث
باحثة مؤلف شيخ فقيه إمام مسلم سالم ضيف صديق اسم خبر فعل فاعل
أصل نص دليل وجه حق شرط عدد مبلغ طريق سؤال جواب عنوان
رسول رب عبد قول كلام مال أهل عدم وجود فرق وقت يوم ليلة بدء
صباح مساء صوت شمس قمر مدينة قرية مدرسة جامعة مسجد مكتبة غرفة ساعة
أول آخر جميع بعض كل أحد نصف مثل غير نفس
مجموعة نتيجة طريقة قيمة صفة ضرورة أهمية معرفة لغة كلمة مسألة مقدمة
مبحث مباحث موضوع تقسيم دلالة دلالات أصول فروع مسائل اختلاف
أحكام أحوال أقسام فقه موضع ألفاظ أنواع طلاب تلاميذ أطفال
مفتاح ضوء سطح لون وسط طرف جانب نهاية بداية جزء نوع كثير
قواعد شروط أدلة نصوص أمثلة صور فائدة صيغة سبب مثال أثر
تأثير دور دراسة مراجعة تحديد تحقيق بيان تقرير قراءة استعمال
مفهوم حدود مجال ثبوت وجهة فضل نظام تعليم تحليل تعريف
استخدام اعتبار تطبيق تأصيل استنباط استدلال نور منزل جدار سماء بحر
سيارة حديقة رجال نساء جلوس مطلع نبات مقاصد أركان مجلس بناء
أسباب أعضاء فريق نتائج بحوث مهمة قسم مبدأ خلق فن قوة ثروة عطاء أمانة ظلام
"""
ADJECTIVES = """
جديد قديم كبير صغير جميل طويل قصير جيد مجتهد نشيط صالح ناجح كريم سعيد
حسن ذكي سريع بطيء قوي ضعيف عظيم مشهور مهم مفيد واضح صعب سهل قريب بعيد
قائم حاضر غائب مريض بصير ثابت صحيح عادل مخلص محبوب متفوق ماهر بارع
واسع مفتوح مغلق مسرور نظيف مضيء مصري أمين متعب حار بارد ممتع مثمر
مشرق غزير لطيف فائز متأخر مشغول متفتح جالس واقف مرتفع معتدل
متعاون أول ثالث رابع أخير سابق لاحق مذكور خاص أصلي نادر مقصود
علمي عربي شرعي فقهي أصولي عملي نظري سليم كامل واجب جائز باطل لازم
موجود معلوم معروف محرم مختلف ممكن متفق معتبر متعلق ظاهر راجح معتمد
"""
DOUBLED = [
    "أتم", "أجل", "أحق", "أخص", "أدق", "أشد", "أصح", "أصلي", "أصولي", "أعم",
    "أقل", "أم", "أهم", "بر", "تام", "جد", "جندي", "جو", "حار", "حب",
    "حج", "حد", "حر", "حق", "حي", "خاص", "خط", "ذكي", "رب", "رد",
    "سر", "شاب", "شر", "شرطي", "شرعي", "شك", "صف", "ضال", "ضم", "عام",
    "عدو", "عربي", "علمي", "علي", "عملي", "فقهي", "فن", "قوي", "كل", "محل",
    "مصري", "مهم", "نبي", "نص", "نظري", "نمو",
]
BROKEN_AT = {"أوقات", "أصوات", "أبيات", "أموات", "أشتات", "نبات", "ثبات", "فرات", "سبات", "ميقات"}
STATIC = """
الذي التي الذين اللاتي اللائي اللواتي الآن أين متى إذ إذا
لو إنما لا إلا كما لم لن كي حتى هل ربما قد أمس نعم لماذا كيف هنا حيث
لأنها هذاك ذلكم كلما هذهما اللذان اللتان اللذين اللتين اللهم
"""
COMPARATIVES = """
أكثر أكبر أقل أحسن أفضل أوسع أدق أشهر أهم أعظم أظهر أقرب أبعد أرجح
أصعب أسهل أعم أخص أتم أصح أوضح أقدم أبسط أشد
"""

POSSESSED = [
    "مسائل", "مباحث", "أصول", "فروع", "أحكام", "أمثلة", "أقسام", "أسباب", "شروط", "أنواع",
    "صور", "مقاصد", "كتب", "أدلة", "قواعد", "آراء", "نتائج", "كلمات", "أبواب", "آثار",
    "أهداف", "أعضاء", "أجزاء", "أسماء",
]

AGENTS = """
طالب معلم تلميذ طفل باحث كاتب مدرس مدير طبيب أستاذ مهندس عامل موظف
فلاح مزارع لاعب مسافر عالم فقيه مؤلف مؤرخ ناقد شاعر قارئ شرطي
رئيس وزير ملك أمير شاب ضيف صديق خطيب سائق قائد حارس بائع تاجر
متحدث محاضر مؤمن زميل زائر
"""
OBJECTS = """
الدرس الكتاب القصة الرسالة القصيدة النص المقال المقالة الفصل الواجب
القلم الصفحة الخطاب التفاحة الطعام الخبز الحليب الماء الباب النافذة الجائزة
المسألة القاعدة المسائل الدروس الكتب الأوراق الأزهار الثمار الزرع
القمح الحقل الخطة البحث النتائج التقرير الكرة السيارة اللوح السؤال الاجتماع المسجد الجملة
"""


def lexicon(governors=None):
    words = {}

    def add(kind, forms, *, linked=True):
        for form in forms.split():
            stem = form.removeprefix("ال")
            word = Word(kind, stem in DOUBLED, stem.endswith("ات") and stem not in BROKEN_AT)
            words[form] = word
            if linked:
                words["و" + form] = words["ف" + form] = word

    adjectives = ADJECTIVES.split()
    female_plurals = [a + "ات" for a in adjectives]
    adjectives += [a + "ة" for a in adjectives] + female_plurals
    add("indef_adj", " ".join(adjectives), linked=False)
    add("adj", " ".join("ال" + a for a in adjectives), linked=False)
    add("noun", BARE_NOUNS, linked=False)
    add("definite", " ".join("ال" + w for w in sorted(BROKEN_AT)), linked=False)
    add(
        "definite",
        "الإنسان العنوان الزمان المكان اللسان الإيمان القرآن البيان البرهان البستان العين الدين اليقين القانون الكون الفنون اللون الوطن الأمان القلم النحو العضو النمو العدو العفو الجو الفكر",
        linked=False,
    )
    add("definite", " ".join("ال" + w for w in sorted(DOUBLED) if "ال" + w not in words), linked=False)
    add("agent", " ".join("ال" + w for w in AGENTS.split()), linked=False)
    add("agent", "الشيخ الرجل الولد الابن الأب الأخ الإمام القبطان الجندي", linked=False)
    add("female", " ".join("ال" + w + "ة" for w in AGENTS.split()), linked=False)
    add("female", " ".join("ال" + w + "ات" for w in AGENTS.split()), linked=False)
    add("female", "البنت الأم الأخت المرأة الحكومة الهيئة اللجنة الجامعة المحكمة المؤسسة", linked=False)
    add("patient", OBJECTS, linked=False)
    words["العام"] = Word("definite")  # year. A technical term can call for a doubled م.
    add("comparative", COMPARATIVES, linked=False)
    add("transitive", TRANSITIVE)
    add("verb", INTRANSITIVE)
    add("object_verb", WITH_SUBJECT)
    add("transitive", "دخل يدخل تدخل راجع")
    add("verb", "جاءت حضرت ذهبت وصلت خرجت نجحت جلست عادت سافرت ظهرت طلعت سقطت ارتفعت قالت قامت")
    add(
        "ambiguous_t",
        "قرأت كتبت شاهدت سمعت درست فهمت وجدت أخذت قابلت شكرت احترمت حملت حفظت راجعت فتحت أغلقت سألت تركت أكلت سلمت أنجزت عرفت لاحظت بحثت ذكرت شرحت دخلت",
    )
    add(
        "verbal_noun",
        "بحث كتب رسم غسل علم حكم شرح أخذ ذكر منع جمع حمل قطع طلب عمل رفع عرض حل وصف نقل حفظ فهم",
    )
    add("prep", " ".join(SYN_PREPS), linked=False)
    add("inna", "إن أن لأن بأن كأن لكن لعل ليت")
    add("kana", "كان كانت يكون تكون ليس ليست أصبح أصبحت ظل بات صار صارت أمسى أضحى يزال زال يكن تكن")
    add(
        "pronoun",
        "هو هي هما أنا نحن أنت أنتم هم هن إنه أنها لأنه كأنه لكنه لها له فيه عليه فيها عليها إليه منها منه عنده لهم",
    )
    add("demo", "هذا هذه ذلك تلك هؤلاء أولئك")
    add("name", "محمد خالد زيد عمرو بكر علي محمود")
    add("bin", "بن", linked=False)
    add(
        "number", "ثلاثة أربعة خمسة ستة سبعة ثمانية تسعة عشرة ثلاث أربع خمس ست سبع ثمان تسع عشر", linked=False
    )
    add("diptote", "أحمد إبراهيم يوسف عثمان عمر طلحة فاطمة مريم زينب عائشة سعاد مكة مصر بغداد دمشق رمضان")
    add("fixed", STATIC)
    add("fixed", "اليوم")
    add("adverb", "تحته فوقه أمامه عندها بعدها قبله قبلها بعده بينهما بينه خلالها تحتها فوقها")
    headings = "مقدمة خاتمة تمهيد خلاصة تنبيه ملخص فهرس فصل فرع تعريف نتيجة"
    add("heading", headings, linked=False)
    add("title", " ".join("ال" + w for w in headings.split() if w != "فصل"), linked=False)
    add("possession", " ".join(w + s for w in POSSESSED for s in ("ها", "ه", "هم", "نا")), linked=False)
    for form, kind in (governors or {}).items():
        if form not in words:
            words[form] = Word("adj", doubled=True) if kind == "adj_doubled" else Word(kind)
    return words


PREFIXES = (
    ("بال", "attached_prep"),
    ("لل", "attached_prep"),
    ("كال", "attached_prep"),
    ("وال", "coordinated"),
    ("فال", "coordinated"),
    ("ال", "definite"),
)
FIXED_FINALS = "اىآوين"


def classify(form, words):
    if form in words:
        return words[form]
    for prefix, kind in PREFIXES:
        length = len(form) - len(prefix)
        if form.startswith(prefix) and 2 <= length <= 10 and form[-1] not in FIXED_FINALS:
            return Word(kind, plural_at=length >= 3 and form.endswith("ات"))
    return Word("noun" if form.endswith("ة") else "other")


def context_tag(kind):
    if kind in {"definite", "adj", "patient", "title"}:
        return "al"
    if kind in {"nom_cue", "acc_cue", "other"}:
        return ""
    if kind == "heading":
        return "noun"
    return kind


# Left-hand states carry the role of the preceding word to its dependents.
# First matching rule wins. A bare noun followed by a definite complement
# forms a construct, so it takes a short vowel rather than tanwin.
@dataclass(frozen=True)
class Rule:
    left: str
    current: str
    right: str
    state: str
    vowel: str = ""


DEFINITE = "definite adj agent female patient title"
COMPLEMENT = DEFINITE + " demo name diptote"
SUBJECT = "verb kana pronoun nom_cue"
TRANSITIVE_HEAD = "transitive verbal_noun"
OBJECT = "trans_subject object_verb ambiguous_t acc_cue"
RULES = (
    Rule("prep compound_object compound_genitive compound_subject", "demo", "", "demo_genitive"),
    Rule("inna", "demo", "", "demo_acc"),
    Rule(OBJECT, "demo", "", "demo_acc"),
    Rule("demo_acc", DEFINITE, "", "object", ACC),
    Rule("demo_genitive", DEFINITE, "", "genitive", GEN),
    Rule("verb pronoun kana nom_cue", "demo", "", "demo_nom"),
    Rule("demo_nom", DEFINITE, "", "subject", NOM),
    Rule("verb nom_cue", "adverb", "", "fronted"),
    Rule("fronted", DEFINITE, "", "subject", NOM),
    Rule("prep", "verbal_noun", COMPLEMENT, "compound_genitive", GEN),
    Rule("inna", "verbal_noun", COMPLEMENT, "compound_inna", ACC),
    Rule("noun compound_subject compound_genitive", "verbal_noun", COMPLEMENT, "compound_genitive", GEN),
    Rule("compound_object compound_genitive", "noun", COMPLEMENT, "compound_genitive", GEN),
    Rule("trans_subject", "adj", "", "trans_subject", NOM),
    Rule("ambiguous_t", "female", "", "trans_subject", NOM),
    Rule("transitive verbal_noun", "patient", "", "object", ACC),
    Rule("subject inna_subject", "transitive", "", "implied_subject"),
    Rule("implied_subject", DEFINITE, "", "object", ACC),
    Rule(TRANSITIVE_HEAD, DEFINITE, "", "trans_subject", NOM),
    Rule(OBJECT, DEFINITE, "", "object", ACC),
    Rule("prep compound_subject compound_object compound_genitive", DEFINITE, "", "genitive", GEN),
    Rule("inna", DEFINITE, "", "inna_subject", ACC),
    Rule("kana", DEFINITE, "", "kana_subject", NOM),
    Rule("verb pronoun nom_cue passive", DEFINITE, "", "subject", NOM),
    Rule("object", "adj coordinated", "", "object", ACC),
    Rule("genitive attached_prep", "adj", "", "genitive", GEN),
    Rule("subject trans_subject", "adj coordinated", "", "subject", NOM),
    Rule("inna_subject", "adj coordinated", "", "inna_subject", ACC),
    Rule("kana_subject", "adj coordinated", "", "kana_subject", NOM),
    Rule("prep", "comparative", "noun verbal_noun possession " + DEFINITE, "compound_genitive", GEN),
    Rule("compound_genitive", "possession", "", "fronted"),
    Rule("fronted", "noun", COMPLEMENT, "compound_subject", NOM),
    Rule("prep", "noun heading", COMPLEMENT, "compound_genitive", GEN),
    Rule("inna", "noun heading", COMPLEMENT, "compound_inna", ACC),
    Rule(TRANSITIVE_HEAD, "noun heading", COMPLEMENT, "compound_trans", NOM),
    Rule(OBJECT, "noun heading", COMPLEMENT, "compound_object", ACC),
    Rule(SUBJECT, "noun heading", COMPLEMENT, "compound_subject", NOM),
    Rule("compound_inna", DEFINITE, "", "inna_complement", GEN),
    Rule("compound_trans", DEFINITE, "", "trans_complement", GEN),
    Rule("trans_complement", DEFINITE, "", "object", ACC),
    Rule("subject pronoun inna_subject inna_complement demo", "indef_adj", DEFINITE, "compound_subject", NOM),
    Rule(
        "subject pronoun inna_subject inna_complement demo predicate", "indef_adj", "", "predicate", NOM_INDEF
    ),
    Rule("verb transitive verbal_noun", "name", "bin", "subject", NOM),
    Rule("transitive verbal_noun", "name", "", "trans_subject", NOM_INDEF),
    Rule("verb", "name", "", "subject", NOM_INDEF),
    Rule("verb", "diptote", "", "subject", NOM),
    Rule(TRANSITIVE_HEAD, "diptote", "", "trans_subject", NOM),
    Rule("prep", "diptote", "", "genitive", ACC),
    Rule("prep", "name", "bin", "genitive", GEN),
    Rule("prep", "name", "", "genitive", GEN_INDEF),
    Rule("inna object_verb trans_subject", "diptote", "", "object", ACC),
    Rule("subject trans_subject", "bin", "", "compound_subject", NOM),
    Rule("genitive", "bin", "", "compound_genitive", GEN),
    Rule("prep", "noun", "indef_adj", "genitive_indef", GEN_INDEF),
    Rule("genitive_indef", "indef_adj", "", "genitive_indef", GEN_INDEF),
    Rule("subject inna_subject inna_complement demo", "noun", COMPLEMENT, "compound_subject", NOM),
    Rule("subject inna_subject inna_complement demo", "noun", "", "predicate", NOM_INDEF),
    Rule("subject inna_complement inna_subject", "number", "", "predicate", NOM_INDEF),
    Rule("subject inna_complement inna_subject", "verbal_noun", "indef_adj", "predicate", NOM_INDEF),
    Rule("genitive", "noun", "indef_adj", "subject", NOM_INDEF),
    Rule("predicate", "coordinated", "noun indef_adj", "subject", NOM),
    Rule("verb pronoun", "noun", "indef_adj", "subject", NOM_INDEF),
    Rule("topic_construct", DEFINITE, "", "topic_complement", GEN),
    Rule("topic_complement", "indef_adj number", "", "predicate", NOM_INDEF),
    Rule(
        "^",
        DEFINITE + " coordinated",
        "indef_adj verb transitive adj pronoun noun verbal_noun prep",
        "subject",
        NOM,
    ),
    Rule("^", "noun heading", DEFINITE, "topic_construct", NOM),
    Rule("^", "heading", "", "subject", NOM_INDEF),
    Rule("^", "title", "", "subject", NOM),
    Rule("^", "demo", DEFINITE, "demo_nom"),
)


def infer_endings(tags):
    state = "^"
    for index, word in enumerate(tags):
        following = tags[index + 1].kind if index + 1 < len(tags) else None
        for rule in RULES:
            if (
                state in rule.left.split()
                and word.kind in rule.current.split()
                and (not rule.right or following in rule.right.split())
            ):
                state = rule.state
                yield word.ending(rule.vowel)
                break
        else:
            state = word.kind
            yield ""


# A form such as كتب can be a plural noun or a verb. Inflect the stem as
# an active verb only in the corresponding context, keeping manual marks.
PERFECT = """
كَتَبَ قَرَأَ شَرَحَ فَهِمَ دَرَسَ حَفِظَ رَاجَعَ فَتَحَ أَغْلَقَ رَسَمَ
حَمَلَ شَاهَدَ سَمِعَ شَرِبَ أَكَلَ زَرَعَ حَصَدَ صَنَعَ غَسَلَ قَدَّمَ
جَمَعَ رَفَعَ عَرَضَ حَلَّ بَحَثَ أَخَذَ نَقَلَ ذَكَرَ طَلَبَ وَضَعَ
دَخَلَ قَابَلَ وَصَفَ نَاقَشَ اسْتَخْرَجَ اسْتَنْبَطَ اسْتَعْمَلَ
أَثْبَتَ اسْتَخْدَمَ اسْتَنْتَجَ أَضَافَ أَعْلَنَ وَجَدَ تَتَبَّعَ
أَكْرَمَ سَاعَدَ أَتَمَّ شَكَرَ أَرْسَلَ حَدَّدَ أَجَابَ أَوْضَحَ حَضَرَ الْتَقَطَ أَعْرَبَ
"""
IMPERFECT = """
يَكْتُبُ يَقْرَأُ يَشْرَحُ يَفْهَمُ يَدْرُسُ يَحْفَظُ يُرَاجِعُ يَفْتَحُ
يَحْمِلُ يَرْسُمُ يَسْمَعُ يَطْلُبُ يَشْرَبُ يَزْرَعُ يَجْمَعُ يَجِدُ
يَدْخُلُ يُنَاقِشُ يُقَدِّمُ يُعِيدُ يَتَنَاوَلُ يَعْرِضُ يَسْتَنْتِجُ
"""


def contextual_readings():
    for reading in PERFECT.split():
        form, marks = parse_word(reading)
        for prefix in ("", "و", "ف"):
            positions = list(enumerate(marks, len(prefix)))
            yield prefix + form, "", ":agent", positions
            yield prefix + form + "ت", "", ":female", positions + [(len(prefix + form), GEN)]
        for previous in ("قد", "وقد", "فقد", "لقد"):
            yield form, previous, "", list(enumerate(marks))
    for reading in IMPERFECT.split():
        form, marks = parse_word(reading)
        for previous in ("لم", "لن", "أن", "كي"):
            yield form, previous, "", list(enumerate(marks[:-1]))
    for head in ("مبحث", "مباحث", "دلالة", "لفظ", "تخصيص", "صيغة", "تعريف", "حكم", "معنى"):
        yield "العام", head, "", [(4, SHADDA + GEN)]
    for prefix in ("", "و", "ف"):
        for word, following in (("سَلَّمْتُ", "على"), ("نَظَرْتُ", "إلى")):
            form, marks = parse_word(word)
            yield prefix + form, "", following, list(enumerate(marks, len(prefix)))
        for following in ("النبي", "الرسول", "نبيه", "رسوله"):
            yield prefix + "سنة", "", following, [(len(prefix), "ُ"), (len(prefix) + 1, "َّ")]
    # Case falls on the stem before an attached pronoun. The ه of the
    # pronoun also takes kasra after a kasra.
    for stem in COMPARATIVES.split() + POSSESSED:
        ending = SHADDA + GEN if stem in DOUBLED else GEN
        for suffix in ("ه", "ها", "هم", "نا"):
            marks = [(len(stem) - 1, ending)]
            if suffix in ("ه", "هم"):
                marks.append((len(stem), GEN))
            yield stem + suffix, ":prep", "", marks
            if stem in POSSESSED:
                yield stem + suffix, ":comparative", "", marks
