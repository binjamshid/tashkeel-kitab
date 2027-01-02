import Foundation

/// A clause-local analysis. All offsets count base letters in the original word,
/// including proclitics. No normalization or spelling repair is applied to output.
struct ArabicGrammar {
    struct Decision: Sendable {
        var reading: String
        var role: String
        var roleEN: String
        var state: String
        var stateEN: String
        var sign: String
        var signEN: String
        var reason: String
        var reasonEN: String
        var governor: Int?
        var carrier: Int?
        var root: String?
        var pattern: String?
        var pos: String
        var posEN: String
        var alternatives: [String]
        var uncertain: Bool

        /// Boundaries between clitics and the host, counted in Arabic bases.
        var cuts: [Int] = []
        /// The reading is one part of a constrained multi-word analysis.
        /// An independent lexical vote must not change just this member.
        var linkedReading = false
        /// Its arguments share the analysis of an imperfect with a prefixed particle.
        var boundImperfect = false
        /// A pronunciation option at this exact boundary. The underlying
        /// inflection and its carrier stay the same in both displays.
        var linkingVowel: Unicode.Scalar?
        /// Construction-specific links illustrate a rule even when another
        /// interpretation has the same visible role and spelling.
        var illustrationIDs: [String] = []

        var hasResolvedRole: Bool { role != unknown.ar }

        /// Internal mode also suppresses a predicted terminal vowel when the
        /// role is unresolved or indeclinable. This is not a claim of case.
        func displayEnding(in original: String) -> Int? {
            if let carrier { return carrier }
            guard !hasResolvedRole || state == fixed.ar || state == noRole.ar else { return nil }
            let n = original.count
            return n == 0 ? nil : n - 1
        }
    }

    static func analyze(_ words: [String], baseline: [String], pending: Bool = false) -> [Decision] {
        let tokens = words.enumerated().map { i, word in
            Token(word, baseline: baseline.indices.contains(i) ? baseline[i] : "")
        }
        var parser = Parser(tokens: tokens, pending: pending)
        return parser.run()
    }
}

private typealias Mark = Unicode.Scalar
private let fatha: Mark = "\u{064E}"
private let damma: Mark = "\u{064F}"
private let kasra: Mark = "\u{0650}"
private let fathatan: Mark = "\u{064B}"
private let dammatan: Mark = "\u{064C}"
private let kasratan: Mark = "\u{064D}"
private let sukun: Mark = "\u{0652}"
private let shadda: Mark = "\u{0651}"
private let vowels: Set<Mark> = [fatha, damma, kasra, fathatan, dammatan, kasratan, sukun]
private let letters = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)

private struct Spelling {
    var bare = ""
    var marks = [[Mark]]()
    var valid = true

    init(_ text: String) {
        for scalar in text.unicodeScalars {
            if letters.contains(scalar) {
                bare.unicodeScalars.append(scalar)
                marks.append([])
            } else if !marks.isEmpty && (vowels.contains(scalar) || scalar == shadda || scalar.value == 0x0670) {
                marks[marks.count - 1].append(scalar)
            } else {
                valid = false
            }
        }
        valid = valid && !marks.isEmpty
    }

    func vowel(_ i: Int) -> Mark? {
        marks.indices.contains(i) ? marks[i].first(where: vowels.contains) : nil
    }

    func matches(_ form: Spelling, at start: Int, ignoringLast: Bool = false, solar: Bool = false) -> Bool {
        guard start >= 0, start + form.marks.count <= marks.count else { return false }
        for j in form.marks.indices {
            if ignoringLast && j == form.marks.count - 1 { break }
            if let actual = vowel(start + j), actual != form.vowel(j) { return false }
            if marks[start + j].contains(shadda) && !form.marks[j].contains(shadda) && !(solar && j == 0) { return false }
        }
        return true
    }
}

/// Baseline marks are soft. A lexical template supersedes them, and supplied
/// scalars always win, including a supplied shadda independent of the vowel.
private struct Surface {
    let source: Spelling
    var marks: [[Mark]]
    var conflict: Bool

    init(_ source: Spelling, _ baseline: Spelling) {
        self.source = source
        marks = baseline.valid && source.bare == baseline.bare ? baseline.marks : source.marks
        conflict = source.marks.contains {
            $0.filter(vowels.contains).count > 1 || Set($0).count != $0.count ||
                ($0.contains(shadda) && $0.contains(sukun))
        }
    }

    mutating func apply(_ form: String, at start: Int, inflected: Bool = false, solar: Bool = false) {
        let template = Spelling(form)
        guard template.valid, start >= 0, start + template.marks.count <= marks.count,
            source.bare.dropFirst(start).prefix(template.marks.count) == template.bare
        else { return }
        if !source.matches(template, at: start, ignoringLast: inflected, solar: solar) { conflict = true }
        for j in template.marks.indices { marks[start + j] = template.marks[j] }
    }

    mutating func set(_ i: Int, _ vowel: Mark?) {
        guard marks.indices.contains(i) else { return }
        if let supplied = source.vowel(i), supplied != vowel { conflict = true }
        marks[i].removeAll(where: vowels.contains)
        if vowel == sukun && (source.marks[i].contains(shadda) || marks[i].contains(shadda)) {
            conflict = true
            return
        }
        if let vowel { marks[i].append(vowel) }
    }

    mutating func double(_ i: Int) {
        guard marks.indices.contains(i) else { return }
        // A guessed sukūn cannot remain under the shadda of a sun letter.
        // A supplied sukūn wins over the proposed assimilation.
        if source.vowel(i) == sukun {
            conflict = true
            marks[i] = source.marks[i]
            return
        }
        marks[i].removeAll { $0 == sukun }
        if !marks[i].contains(shadda) { marks[i].insert(shadda, at: 0) }
    }

    var reading: String {
        var result = ""
        for (i, letter) in source.bare.unicodeScalars.enumerated() {
            result.unicodeScalars.append(letter)
            var cluster = source.marks[i]
            for mark in marks[i] where !cluster.contains(mark) {
                if vowels.contains(mark) && cluster.contains(where: vowels.contains) { continue }
                if mark == sukun && cluster.contains(shadda) || mark == shadda && cluster.contains(sukun) { continue }
                cluster.append(mark)
            }
            result.unicodeScalars.append(contentsOf: cluster)
        }
        return result
    }
}

private typealias Label = (ar: String, en: String)
private let unknown: Label = ("غير محسوم", "Unresolved")
private let fixed: Label = ("مبني", "Indeclinable")
private let noSign: Label = ("لا علامة إعراب", "No inflectional sign")
private let noRole: Label = ("لا محل له من الإعراب", "No syntactic case")
private let nounPOS: Label = ("اسم", "Noun")
private let particlePOS: Label = ("حرف", "Particle")
private let review: Label = (
    "تحتمل الكلمة أكثر من قراءة أو تحتاج إلى سياق أوضح.",
    "Multiple readings are possible or more context is needed."
)

private extension ArabicGrammar.Decision {
    init(
        _ surface: Surface, _ pos: Label, _ role: Label, _ state: Label, _ sign: Label,
        _ reason: Label, governor: Int? = nil, carrier: Int? = nil, uncertain: Bool = false
    ) {
        self.init(
            reading: surface.reading, role: role.ar, roleEN: role.en, state: state.ar, stateEN: state.en,
            sign: sign.ar, signEN: sign.en, reason: reason.ar, reasonEN: reason.en,
            governor: governor, carrier: carrier, root: nil, pattern: nil, pos: pos.ar, posEN: pos.en,
            alternatives: [], uncertain: uncertain || surface.conflict)
        if surface.conflict {
            self.state = unknown.ar
            self.stateEN = unknown.en
            self.sign = unknown.ar
            self.signEN = unknown.en
            self.reason = "حُفظ الضبط المكتوب لتعارضه مع القراءة المقترحة. راجع التحليل."
            self.reasonEN = "The supplied marks conflict with this analysis and have been preserved. Review the reading."
        }
    }
}

private func words(_ list: String) -> Set<String> {
    Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
}

private func forms(_ list: String) -> [String: String] {
    var result = [String: String]()
    for item in list.split(whereSeparator: \.isWhitespace) {
        let form = String(item)
        result[Spelling(form).bare] = form
    }
    return result
}

private let prepositions = forms("فِي عَلَى إِلَى عَنْ مِنْ حَتَّى مُنْذُ مُذْ رُبَّ")
private let accusatives = forms("إِنَّ أَنَّ كَأَنَّ لَكِنَّ لَيْتَ لَعَلَّ")
private let copulas = forms("كَانَ كَانَتْ صَارَ صَارَتْ أَصْبَحَ أَصْبَحَتْ أَضْحَى أَمْسَى بَاتَ ظَلَّ لَيْسَ لَيْسَتْ زَالَ")
private let conjunctions = forms("ثُمَّ أَوْ بَلْ وَ فَ أَمْ")
private let subjunctives = forms("لَنْ أَنْ كَيْ إِذَنْ لِكَيْ")
private let jussives = forms("لَمْ لَمَّا")
private let demonstratives = forms("هَذَا هَذِهِ ذَلِكَ تِلْكَ هَؤُلَاءِ أُولَئِكَ")
private let pronouns = forms("أَنَا نَحْنُ أَنْتَ أَنْتُمْ أَنْتُمَا أَنْتُنَّ هُوَ هِيَ هُمَا هُمْ هُنَّ")
private let relatives = forms("الَّذِي الَّتِي الَّذِينَ اللَّاتِي اللَّائِي")
private let questions = forms("هَلْ أَيْنَ مَتَى كَيْفَ مَاذَا لِمَاذَا كَمْ")
private let particles = forms("يَا إِلَّا لَا مَا قَدْ سَوْفَ إِذَا لَوْ إِنَّمَا إِذْ")
private let suffixes = ["هما", "كما", "هم", "هن", "كم", "كن", "نا", "ها", "ه", "ك", "ي"]
private let diptotes = words(
    "أحمد عمر عثمان إبراهيم إسماعيل يوسف يعقوب زينب فاطمة مريم سعاد عائشة مكة دمشق بغداد مصر أفضل أكبر أصغر أحسن أحمر أخضر أزرق أصفر عطشان حمزة طلحة أسامة حذيفة معاوية قتادة"
)
private let properNames = diptotes.union(
    words("الله محمد علي خالد سعيد زيد عمرو بكر حسن محمود سعد هند مروان مصطفى موسى عيسى ليلى سلمى"))
private let fiveNouns = words("أبو أبا أبي أخو أخا أخي حمو حما حمي فو فا في ذو ذا ذي")
private let brokenAT = words("أبيات أصوات أوقات أموات نبات ثبات سبات فرات ميقات")
private let sun = Set("تثدذرزسشصضطظلن")
private let nominalForms = forms(
    """
    اللَّه رَحْمَة حَمْد عَبْد فَضْل
    أَسَد كَسَل حَسَد تَهَوُّر سِحْر بَطَل أَبْطَال شَرَف وَاعِظ شَاهِد شَهِيد عَلِيم دَلِيل
    أَيُّهَا أَيَّتُهَا قَوْم صِدْق كَذِب صَفْحَة عَيْن أَنْفُس أَعْيُن جَمِيع طَعَام سَمَاء نُجُوم شَجَرَة إِنْسَان غَيْر
    أُسْبُوع شَهْر سَنَة عَام لَيْلَة جُمُعَة مَرَّة ظُهْر فَجْر أَذَان مَوْت زَرْع زُجَاج سَيْل أَمْطَار
    شَرْح جَار كَرَم سَفَر طَرِيق جُهْد أَمْر مُرُور تَمْر خُبْز تُفَّاحَة عِنَب لَبَن حَلِيب إِمَام قَارِئ كَلَام مَوْضُوع مَدْخَل غَزَارَة
    زَمَن عَهْد عَصْر بَحْر سُوق عَصَا سِلْم أَرْض زَهْرَة سَبِيل قِطَار ضَيْف لُغَة صَيْف بِشْر شِتَاء أَمَانَة
    مُسَافِر مُؤْمِن مُوَاطِن مُحَرِّر مُشْرِف مُتَسَابِق مُسْتَخْدِم مُحَاسِب مُرَاقِب بَاحِث مُدَرِّس مُسْتَمِع طَبِيب
    مُمَرِّضَة بَاحِثَة وَاجِب عَمَل مَوْعِد وَعْد وَقْت فُرْصَة دِرَاسَة مُتَنَبِّي إِخْوَة
    أَبُو أَبَا أَبِي أَخُو أَخَا أَخِي حَمُو حَمَا حَمِي ذُو ذَا ذِي فُو فَا
    خَطّ نَصّ رَبّ عَمّ أُسْرَة أَوْلَاد أَصْدِقَاء أَشْجَار أَنْهَار نَهْر حَقِيبَة بُسْتَان بِنَاء
    كَاتِب طَالِب طَالِبَة دَرْس كِتَاب مُعَلِّم مُعَلِّمَة مُهَنْدِس مُهَنْدِسَة مُسْلِم عَامِل مُوَظَّف
    طُلَّاب تَلَامِيذ رِجَال أَطْفَال كُتُب بُيُوت أَبْوَاب مَدْرَسَة مَكْتَبَة بَيْت بَاب فَصْل صَفّ
    عِلْم طَلَب فَتْح شُكْر حَمْل رَسْم قَلَم وَلَد رَجُل طِفْل بِنْت فَتَى قَاضِي دَاعِي مُصْطَفَى مَدِينَة شَمْس قَمَر نُور
    مُدِير صَدِيق أُسْتَاذ أُخْت أُمّ أَب أَخ اِبْن رَسُول طَبِيب شَيْخ ضَيْف صَاحِب قَلْب
    مَسْجِد مَسَاجِد مَدَارِس مَصَابِيح مَفَاتِيح قِصَّة رِسَالَة سَيَّارَة مَاء خَبَر حَقّ
    حَمْزَة طَلْحَة أُسَامَة حُذَيْفَة مُعَاوِيَة قَتَادَة
    أَحْمَد مُحَمَّد عَلِيّ خَالِد عُمَر زَيْد هِنْد زَيْنَب فَاطِمَة يُوسُف إِبْرَاهِيم عُثْمَان
    عَشَر أَحَد نَفْس مَال ذَهَب يَوْم سَاعَة صَبَاح مَسَاء خَيْر شَرّ
    قَاض دَاع سَاع وَاد حَال ضَوْء وَجْه عِنْد فَوْق تَحْت بَيْن قَبْل بَعْد أَمَام خَلْف مَعَ غَيْر كُلّ بَعْض بِلَاد حَدِيقَة
    """)
private let adjectives = forms(
    """
    غَفُور رَحِيم رَحْمَن
    فَائِز مَذْمُوم مَحْمُود مُسْتَحِقّ ضَعِيف دَائِم بَارِد سَاخِن حَارّ لَطِيف فَصِيح شُجَاع وَفِيّ نَظِيف مُتْعَب كَثِير قَلِيل مُتَأَخِّر مُتَقَدِّم مُسْتَعِدّ مُتَأَلِّق مُنْتَظِر غَنِيّ فَقِير
    قَادِم مُثْمِر غَافِل صَادِق كَاذِب مَجْهُول
    مُجْتَهِد حَاضِر غَائِب مَاهِر نَشِيط نَاجِح جَدِيد قَدِيم جَمِيل صَغِير كَبِير مَفْتُوح
    مُفِيد طَوِيل قَصِير كَرِيم سَعِيد مَسْرُور مُبْتَسِم ضَاحِك رَاكِض مُسْرِع وَاقِف جَالِس
    صَالِح قَائِم ذَكِيّ قَوِيّ عَالِم فَاضِل حَسَن شَدِيد حَسَنَة أَمِين مُخْلِص مُتَفَوِّق
    وَاسِع مُشْرِق صَعْب سَهْل وَاضِح مَرِيض مَحْبُوب سَرِيع بَعِيد قَرِيب مَوْجُود مُثْمِر
    """)
private let analyses: [String: (String, String)] = [
    "كتاب": ("كتب", "فِعَال"), "كتب": ("كتب", "فُعُل"), "درس": ("درس", "فَعْل"),
    "كاتب": ("كتب", "فَاعِل"), "طالب": ("طلب", "فَاعِل"), "طلاب": ("طلب", "فُعَّال"), "مجتهد": ("جهد", "مُفْتَعِل"),
    "علم": ("علم", "فِعْل"), "معلم": ("علم", "مُفَعِّل"), "مهندس": ("هندس", "مُفَعْلِل"),
    "مسجد": ("سجد", "مَفْعِل"), "مساجد": ("سجد", "مَفَاعِل"), "مدرسة": ("درس", "مَفْعَلَة"),
    "رجل": ("رجل", "فَعُل"), "بيت": ("بيت", "فَعْل"),
]

// Verb entries describe the finite stem, not a sentence. Productive inflection
// is limited to regular stems. Hollow, defective and hamzated alternants are
// registered separately so that the writer never inserts or drops a letter.
private enum Tense { case past, present, command }
private enum Ending { case regular, five, shortened, weak, deleted }
private struct Verb {
    let form: String
    let tense: Tense
    let objects: Int
    let subject: Bool
    let passive: String?
    let ending: Ending
    let root: String?
    let pattern: String?
    let inferred: Bool

    init(
        _ form: String, _ tense: Tense, _ objects: Int, subject: Bool = false,
        passive: String? = nil, ending: Ending = .regular, root: String? = nil, pattern: String? = nil,
        inferred: Bool = false
    ) {
        self.form = form
        self.tense = tense
        self.objects = objects
        self.subject = subject
        self.passive = passive
        self.ending = ending
        self.root = root
        self.pattern = pattern
        self.inferred = inferred
    }

    func voice(_ token: Token, preferActive: Bool = false) -> (form: String, passive: Bool, uncertain: Bool) {
        guard let passive else { return (form, false, false) }
        if passive == form { return (form, true, false) }
        let variableEnding = tense == .present || (tense == .past && subject && token.key.hasSuffix("ت"))
        let activeForm = Spelling(form)
        let passiveForm = Spelling(passive)
        let activeOK = token.source.matches(activeForm, at: token.start, ignoringLast: variableEnding)
        let passiveOK = token.source.matches(passiveForm, at: token.start, ignoringLast: variableEnding)
        if activeOK != passiveOK { return passiveOK ? (passive, true, false) : (form, false, false) }
        let modelPassive =
            token.base.bare == token.source.bare
            && token.base.matches(passiveForm, at: token.start, ignoringLast: variableEnding)
            && !token.base.matches(activeForm, at: token.start, ignoringLast: variableEnding)
        if activeOK && modelPassive && !preferActive { return (passive, true, true) }
        return (form, false, !activeOK)
    }
}

private let verbs: [String: Verb] = {
    var result = [String: Verb]()
    func add(_ verb: Verb) { result[Spelling(verb.form).bare] = verb }
    func register(
        _ list: String, _ tense: Tense, _ objects: Int, _ subject: Bool = false,
        _ ending: Ending = .regular
    ) {
        for form in list.split(whereSeparator: \.isWhitespace) {
            add(Verb(String(form), tense, objects, subject: subject, ending: ending))
        }
    }
    // The middle consonant's imperfect vowel is lexical.
    for (list, vowel, objects) in [
        ("كتب طلب رسم شكر نصر قتل ذكر ترك نشر حضر حصد خلق بلغ", "ُ", 1),
        ("ضرب حمل عرف حفظ غسل سرق", "ِ", 1),
        ("فتح شرح جمع صنع زرع سمع فهم علم شرب قرأ درس أكل أخذ كسر منع رفع دفع قطع سأل بحث", "َ", 1),
        ("نجح ذهب ندم ضحك", "َ", 0), ("جلس نزل رجع نبت", "ِ", 0), ("خرج دخل سجد", "ُ", 0),
    ] {
        for key in words(list) {
            let radicals = Array(key).map(String.init)
            let a = radicals[0]
            let b = radicals[1]
            let c = radicals[2]
            let second = words("سمع فهم علم شرب حفظ ندم ضحك").contains(key) ? "ِ" : "َ"
            let past = a + "َ" + b + second + c
            let passive: String? = objects == 0 ? nil : "\(a)ُ\(b)ِ\(c)َ"
            add(Verb(past + "َ", .past, objects, passive: passive, root: key, pattern: "فَع" + second + "لَ"))
            for suffix in ["ْتُ", "ْنَا", "ُوا", "ْتُمْ", "ْنَ", "َا"] where suffix != "ُوا" || key != "قرأ" {
                add(Verb(past + suffix, .past, objects, subject: true,
                         passive: passive.map { String($0.dropLast()) + c + suffix }, root: key))
            }
            let middle: String
            switch key {
            case "كتب", "طلب", "رسم", "شكر", "نصر", "درس", "أكل", "أخذ": middle = "ُ"
            case "حفظ": middle = "َ"
            case "كسر": middle = "ِ"
            default: middle = vowel
            }
            for prefix in ["ي", "ت", "ن", "أ"] where prefix != "أ" || a != "أ" {
                let stem = "\(prefix)َ\(a)ْ\(b)\(middle)\(c)"
                let pp: String? = objects == 0 ? nil : "\(prefix)ُ\(a)ْ\(b)َ\(c)"
                add(
                    Verb(
                        stem + "ُ", .present, objects, subject: prefix == "أ" || prefix == "ن",
                        passive: pp.map { $0 + "ُ" }, root: key, pattern: "يَفْع" + middle + "لُ"))
                if prefix == "ي" || prefix == "ت" {
                    for (suffix, type) in [
                        ("ُونَ", Ending.five), ("َانِ", .five), ("ِينَ", .five),
                        ("ُوا", .shortened), ("َا", .shortened), ("ِي", .shortened),
                    ] {
                        if prefix == "ي" && suffix.hasPrefix("ِ") { continue }
                        if key == "قرأ" && suffix.hasPrefix("ُ") { continue }
                        add(
                            Verb(
                                stem + suffix, .present, objects, subject: true,
                                passive: pp.map { $0 + suffix }, ending: type, root: key))
                    }
                }
            }
        }
    }
    register(
        "جَاءَ جَاءَتْ حَضَرَ حَضَرَتْ قَامَ قَامَتْ عَادَ وَصَلَ وَصَلَتْ سَافَرَ مَرَّ نَامَ وَقَفَ فَازَ مَاتَ ظَهَرَ غَابَ سَقَطَ سَارَ زَادَ ازْدَادَ امْتَلَأَ انْطَلَقَ اجْتَهَدَ", .past, 0)
    register("أَشْرَقَ أَشْرَقَتْ طَلَعَ طَلَعَتْ ظَهَرَتْ اِنْشَقَّ اِنْشَقَّتْ", .past, 0)
    register("أَقْبَلَ أَقْبَلَتْ أَتَى اِنْكَسَرَ اِلْتَقَى جَدَّ زَادَتْ", .past, 0)
    register("وَجَدَ تَلَقَّى آثَرَ", .past, 1)
    register("اِجْتَهَدُوا اِجْتَهَدَا", .past, 0, true)
    register("صَلَّى تَوَقَّفَ تَوَقَّفَتْ", .past, 0)
    register("اِجْتَهِدِي", .command, 0, true, .shortened)
    register("أَعُوذُ", .present, 0, true)
    register("يَكْذِبُ يَحْكُمُ", .present, 0)
    register("يُنْفِقُ يُبَيِّنُ تُبَيِّنُ يُعَذِّبُ", .present, 1)
    register("أُذَاكِرُ", .present, 1, true)
    register("يُذَاكِرُ تُذَاكِرُ", .present, 1)
    register("مَرَرْتُ ذَهَبْتُ جِئْتُ سَافَرْتُ سِرْتُ وَقَفْتُ جَلَسْتُ", .past, 0, true)
    register("رَأَيْتُ رَأَيْنَا شَاهَدْتُ أَحْبَبْتُ اشْتَرَيْتُ زُرْتُ قَابَلْتُ وَجَدْتُ بَعْتُ قَرَؤُوا", .past, 1, true)
    register("رَأَى شَاهَدَ قَابَلَ زَارَ بَاعَ قَالَ أَحَبَّ أَخْبَرَ", .past, 1)
    register("ظَنَّ أَعْطَى مَنَحَ حَسِبَ جَعَلَ كَسَا", .past, 2)
    register("ظَنَنْتُ أَعْطَيْتُ مَنَحْتُ حَسِبْتُ جَعَلْتُ عَلَّمْتُ", .past, 2, true)
    for (prefix, vowel) in [("ي", "يَ"), ("ت", "تَ"), ("أ", "أَ"), ("ن", "نَ")] {
        let speaker = prefix == "أ" || prefix == "ن"
        add(Verb(vowel + "كُونُ", .present, 0, subject: speaker, root: "كون"))
        add(Verb(vowel + "كُنْ", .present, 0, subject: speaker, root: "كون"))
    }
    register("يَجِيءُ يَقُومُ يَعُودُ يَحْضُرُ يُسَافِرُ يَجْتَهِدُ تَجْتَهِدُ يَصِلُ تَصِلُ", .present, 0)
    register("يَرَى يَدْعُو يَرْمِي يَبْنِي يَخْشَى يَقْضِي", .present, 1, false, .weak)
    register("يَسْعَى يَمْشِي يَجْرِي يَأْتِي يَبْقَى", .present, 0, false, .weak)
    register("يَدْعُ يَرْمِ يَبْنِ يَخْشَ يَقْضِ", .present, 1, false, .deleted)
    register("يَسْعَ يَمْشِ يَجْرِ يَأْتِ يَبْقَ", .present, 0, false, .deleted)
    register("اُكْتُبْ اِقْرَأْ اِفْتَحْ اِحْفَظْ اِفْهَمْ اُطْلُبْ خُذْ كُلْ", .command, 1, true)
    register("اِذْهَبْ اِجْلِسْ اِجْتَهِدْ اُخْرُجْ", .command, 0, true)
    register("اُكْتُبُوا اُكْتُبَا اُكْتُبِي", .command, 1, true, .shortened)
    register("اُدْعُ اِرْمِ اِسْعَ", .command, 1, true, .deleted)
    for (active, passive, root) in [
        ("أَكْرَمَ", "أُكْرِمَ", "كرم"), ("أَرْسَلَ", "أُرْسِلَ", "رسل"),
        ("أَغْلَقَ", "أُغْلِقَ", "غلق"), ("أَهْمَلَ", "أُهْمِلَ", "همل"),
        ("أَنْجَزَ", "أُنْجِزَ", "نجز"), ("أَكْمَلَ", "أُكْمِلَ", "كمل"),
        ("اِسْتَخْرَجَ", "اُسْتُخْرِجَ", "خرج"),
    ] {
        add(Verb(active, .past, 1, passive: passive, root: root))
    }
    for root in ["همل", "غلق", "رسل", "نجز", "كمل", "كرم"] {
        let r = Array(root).map(String.init)
        for prefix in ["ي", "ت", "ن"] {
            let first = prefix + "ُ" + r[0] + "ْ" + r[1]
            add(Verb(first + "ِ" + r[2] + "ُ", .present, 1, subject: prefix == "ن",
                     passive: first + "َ" + r[2] + "ُ", root: root))
        }
    }
    register("أَكْرَمْتُ أَرْسَلْتُ أَغْلَقْتُ شَجَّعْتُ كَافَأْتُ صَحَّحْتُ", .past, 1, true)
    add(Verb("قِيلَ", .past, 1, passive: "قِيلَ", root: "قول"))
    return result
}()

private func knownNoun(_ key: String) -> Bool {
    nominalForms[key] != nil || adjectives[key] != nil || properNames.contains(key) || fiveNouns.contains(key)
}

private func known(_ key: String) -> Bool {
    knownNoun(key) || verbs[key] != nil || key.hasPrefix("ال") || prepositions[key] != nil
        || accusatives[key] != nil || copulas[key] != nil || conjunctions[key] != nil
        || subjunctives[key] != nil || jussives[key] != nil || particles[key] != nil
        || demonstratives[key] != nil || pronouns[key] != nil || relatives[key] != nil || questions[key] != nil
}

private func hasHost(_ key: String) -> Bool {
    if known(key) { return true }
    return suffixes.contains { key.hasSuffix($0) && known(String(key.dropLast($0.count))) }
}

private enum NumberForm { case simple, dual, masculine, feminine, fiveNoun }
/// Evidence on the host only. An oblique form rules out a subject, but
/// cannot distinguish an object from a prepositional or construct complement.
private enum CaseEvidence {
    case nominative, accusative, genitive, oblique, none

    func admits(_ state: Case) -> Bool {
        switch self {
        case .none: return true
        case .nominative: return state == .nominative
        case .accusative: return state == .accusative
        case .genitive: return state == .genitive
        case .oblique: return state == .genitive || state == .accusative
        }
    }
}

private struct Token {
    let raw: String
    let source: Spelling
    let base: Spelling
    var conjunction = false
    var attachedPrep = false
    var article = false
    var suffix = ""
    var key: String
    var stem: String
    var number = NumberForm.simple
    var support = false
    var start = 0
    var end: Int
    var verb: Verb?
    var independent: Bool { !article && !attachedPrep }
    var simpleWord: Bool { independent && suffix.isEmpty }
    var beginsWithWasl: Bool {
        guard !attachedPrep, !conjunction, source.bare.first == "ا" else { return false }
        return article || relatives[key] != nil || ["الله", "اسم", "ابن", "ابنة", "امرأة", "امرؤ",
                                                       "اثنان", "اثنين", "اثنتان", "اثنتين"].contains(key)
    }
    var adjective: Bool { adjectives[stem] != nil || adjectives[key] != nil }
    // The contracted spelling لله has only two bases after the preposition.
    // Keep its lemma and its written offsets separate.
    var contractedName: Bool { key == "الله" && attachedPrep && end - start == 1 }
    var proper: Bool { properNames.contains(key) && !article }
    var definite: Bool { article || !suffix.isEmpty || proper || demonstratives[key] != nil || pronouns[key] != nil }
    var nominal: Bool {
        article || attachedPrep || knownNoun(stem) || number != .simple || support || !suffix.isEmpty
            || key.hasSuffix("ة") || key.hasSuffix("ى")
    }
    var manual: Mark? { source.vowel(end) }
    var tanwin: Bool { manual == dammatan || manual == fathatan || manual == kasratan }
    var caseEvidence: CaseEvidence {
        if support { return .accusative }
        if suffix == "ي" || key.hasSuffix("ى") { return .none }
        switch number {
        case .dual, .masculine:
            let letter = key.hasSuffix("ن") ? key.dropLast().last : key.last
            return letter == "ي" ? .oblique : .nominative
        case .fiveNoun:
            if key.last == "و" { return .nominative }
            if key.last == "ا" { return .accusative }
            return suffix.isEmpty ? .none : .genitive
        case .simple, .feminine:
            if manual == damma || manual == dammatan { return .nominative }
            if manual == kasra || manual == kasratan {
                return number == .feminine ? .oblique : .genitive
            }
            if manual == fathatan { return .accusative }
            if manual == fatha {
                return !article && suffix.isEmpty && (diptotes.contains(key) || isBrokenDiptote)
                    ? .oblique : .accusative
            }
            return .none
        }
    }

    /// Explicit nominal vowels distinguish e.g. كُتُب and دَرْس from
    /// perfect homographs even when the first vowel has not been supplied.
    var markedNoun: Bool {
        if tanwin { return true }
        guard let verb, verb.tense == .past else { return false }
        if let form = nominalForms[key],
            source.matches(Spelling(form), at: start, ignoringLast: true),
            !source.matches(Spelling(verb.form), at: start),
            verb.passive.map({ !source.matches(Spelling($0), at: start) }) ?? true
        {
            return true
        }
        return (manual == kasra || manual == damma) && !verb.subject && verb.ending == .regular
    }
    var finiteCandidate: Verb? { markedNoun ? nil : verb }
    var canBeJussive: Bool {
        guard let verb = finiteCandidate, verb.tense == .present else { return false }
        switch verb.ending {
        case .regular: return manual == nil || manual == sukun || manual == kasra
        case .shortened, .deleted: return true
        case .weak, .five: return false
        }
    }
    var canPossess: Bool {
        !article && suffix.isEmpty && !proper && !support && !tanwin && !adjective
            && (number == .simple || number == .feminine || number == .fiveNoun || !key.hasSuffix("ن"))
    }

    init(_ raw: String, baseline: String) {
        self.raw = raw
        source = Spelling(raw)
        base = Spelling(baseline)
        key = source.bare
        stem = key
        end = source.marks.count - 1
        guard source.valid, end < 128 else { return }

        let rest = String(key.dropFirst())
        if (key.first == "و" || key.first == "ف") && !known(key)
            && (hasHost(rest) || rest.hasPrefix("بال") || rest.hasPrefix("لل")
                || (rest.first == "ب" && hasHost(String(rest.dropFirst()))))
        {
            key = rest
            conjunction = true
            start += 1
        }
        let host = String(key.dropFirst())
        if !known(key) && (key.first == "ب" || key.first == "ك" || key.first == "ل")
            && (host.hasPrefix("ال") || key.hasPrefix("لل") || hasHost(host) && verbs[host] == nil
                || knownNoun(host) && source.vowel(start) == kasra)
        {
            attachedPrep = true
            start += 1
            if key == "لله" {
                key = "الله"
            } else if key.hasPrefix("لل") {
                key = String(host.dropFirst())
                article = true
                start += 1
            } else {
                key = host
            }
        }
        if key.hasPrefix("ال"), key.count > 2, relatives[key] == nil, key != "الله" {
            article = true
            key = String(key.dropFirst(2))
            start += 2
        }
        if !article && !known(key) {
            for ending in suffixes where key.hasSuffix(ending) {
                let candidate = String(key.dropLast(ending.count))
                if knownNoun(candidate) || verbs[candidate] != nil || accusatives[candidate] != nil
                    || prepositions[candidate] != nil || ["علي", "إلي", "لدي"].contains(candidate)
                    || (candidate.count >= 3 && ["هما", "هم", "هن", "كما", "كم", "كن", "ها", "ه"].contains(ending)
                        && (candidate.hasSuffix("ات") || candidate.hasSuffix("ت") || candidate.hasSuffix("ون")
                            || knownNoun(String(candidate.dropLast()))))
                {
                    suffix = ending
                    end -= ending.count
                    key = candidate
                    break
                }
            }
        }
        if !article && !attachedPrep {
            verb = verbs[key]
            // Form IV: أَكْرِمْ is a command, أُكْرِمَ a passive perfect.
            // Do not decide from the medial kasra alone.
            if let perfect = verb, let root = perfect.root, perfect.tense == .past,
               key == "أ" + root, root.count == 3, let passive = perfect.passive,
               source.vowel(start) != damma, source.vowel(end) != fatha,
               source.vowel(end) == sukun || (source.vowel(start) == fatha && source.vowel(end-1) == kasra) {
                let r = Array(root).map(String.init)
                let imperative = "أَ" + r[0] + "ْ" + r[1] + "ِ" + r[2] + "ْ"
                if passive != perfect.form && source.matches(Spelling(imperative), at: start) {
                    verb = Verb(imperative, .command, 1, subject: true, root: root, pattern: "أَفْعِلْ")
                }
            }
            // For an unlisted regular triliteral require *both* distinctive
            // vowels. A single initial ḍamma is also common on nouns.
            if verb == nil && !known(key) && key.count == 3 && source.vowel(start) == damma
                && source.vowel(start + 1) == kasra && source.vowel(end) == fatha
                && !source.marks[start...end].contains(where: { $0.contains(shadda) })
            {
                let r = Array(key).map(String.init)
                let form = r[0] + "ُ" + r[1] + "ِ" + r[2] + "َ"
                verb = Verb(form, .past, 1, passive: form, pattern: "فُعِلَ")
            }
            // The final tāʾ may itself be the subject, or mark agreement
            // with a feminine subject. Its explicit sukūn distinguishes them.
            if key.hasSuffix("ت"), let stemVerb = verbs[String(key.dropLast())], stemVerb.tense == .past,
                source.vowel(end) == sukun || source.vowel(end - 1) == fatha
                    || (source.vowel(start) == damma && source.vowel(end - 1) != sukun && source.vowel(end) == nil)
            {
                verb = Verb(
                    stemVerb.form + "تْ", .past, stemVerb.objects,
                    passive: stemVerb.passive.map { $0 + "تْ" }, root: stemVerb.root)
            }
            if ["علم", "كسر"].contains(key) && source.marks[start + 1].contains(shadda) {
                verb =
                    key == "علم"
                    ? Verb("عَلَّمَ", .past, 2, passive: "عُلِّمَ", root: "علم", pattern: "فَعَّلَ")
                    : Verb("كَسَّرَ", .past, 1, passive: "كُسِّرَ", root: "كسر", pattern: "فَعَّلَ")
            }
        }
        stem = key
        if !article && key.hasSuffix("ا") && key.count > 2 && !known(key) && suffix.isEmpty
            && source.vowel(end) == nil
        {
            support = true
            end -= 1
            stem = String(key.dropLast())
        }
        if fiveNouns.contains(key) && !article && key != "في" {
            number = .fiveNoun
        } else if key.count > 3 && !knownNoun(key) && (key.hasSuffix("ان") || key.hasSuffix("ون") || key.hasSuffix("ين")) {
            let candidate = String(key.dropLast(2))
            let explicitLetter =
                (key.hasSuffix("ان") && source.vowel(end - 2) == fatha && source.vowel(end) == kasra)
                || (key.hasSuffix("ون") && source.vowel(end - 2) == damma && source.vowel(end) == fatha)
                || (key.hasSuffix("ين") && ((source.vowel(end - 2) == kasra && source.vowel(end) == fatha)
                    || (source.vowel(end - 1) == sukun && source.vowel(end) == kasra)))
            // Tāʾ before the dual can stand for a feminine ending. It is
            // not evidence that an unrelated word like زيتون is a plural.
            let feminineDual = candidate.hasSuffix("ت") && !key.hasSuffix("ون")
                && (knownNoun(String(candidate.dropLast()) + "ة") || adjectives[String(candidate.dropLast())] != nil)
            if knownNoun(candidate) || feminineDual || explicitLetter
                || ["عشر", "ثلاث", "أربع", "خمس", "ست", "سبع", "ثمان", "تسع"].contains(candidate)
            {
                stem = candidate
                let plural =
                    key.hasSuffix("ون")
                    || key.hasSuffix("ين") && source.vowel(end) != kasra
                        && source.vowel(end - 1) != sukun && source.vowel(end - 2) != fatha
                        && (source.vowel(end) == fatha || source.vowel(end - 2) == kasra
                            || base.vowel(end) == fatha || !candidate.hasSuffix("ت"))
                number = plural ? .masculine : .dual
            }
        } else if key.hasSuffix("ات") && key.count > 3 && !brokenAT.contains(key) {
            number = .feminine
            stem = String(key.dropLast(2))
        } else if !suffix.isEmpty && key.count > 3 && ["ا", "و", "ي"].contains(String(key.suffix(1)))
            && knownNoun(String(key.dropLast()))
        {
            stem = String(key.dropLast())
            number = key.hasSuffix("ا") || source.vowel(end - 1) == fatha ? .dual : .masculine
        }
        if stem.hasSuffix("ة") && adjectives[String(stem.dropLast())] != nil { stem.removeLast() }
    }

    var surface: Surface {
        var s = Surface(source, base)
        if conjunction { s.set(0, fatha) }
        if attachedPrep {
            let i = conjunction ? 1 : 0
            s.set(i, source.bare.dropFirst(i).first == "ك" ? fatha : kasra)
        }
        if article {
            let solar = key.first.map { sun.contains($0) } ?? false
            s.set(start - 1, solar ? nil : sukun)
            if !attachedPrep || !source.bare.dropFirst(conjunction ? 1 : 0).hasPrefix("لل") {
                if source.vowel(start - 2) == nil { s.set(start - 2, nil) }
            }
        }
        return s
    }

    func attachSuffix(_ s: inout Surface) {
        guard !suffix.isEmpty else { return }
        let vowel = source.vowel(end) ?? s.marks[end].first(where: vowels.contains)
        let front = vowel == kasra || (key.hasSuffix("ي") && (vowel == nil || vowel == sukun))
        let form: String
        switch suffix {
        case "ه": form = front ? "هِ" : "هُ"
        case "هما": form = front ? "هِمَا" : "هُمَا"
        case "هم": form = front ? "هِمْ" : "هُمْ"
        case "هن": form = front ? "هِنَّ" : "هُنَّ"
        case "ها": form = "هَا"
        case "ك": form = source.vowel(end + 1) == kasra ? "كِ" : "كَ"
        case "كم": form = "كُمْ"
        case "كما": form = "كُمَا"
        case "كن": form = "كُنَّ"
        case "نا": form = "نَا"
        default: form = "ي"
        }
        s.apply(form, at: end + 1)
    }
}

private typealias Decision = ArabicGrammar.Decision
private typealias Case = ArabicCase
enum ArabicCase {
    case nominative, accusative, genitive, jussive
    fileprivate var label: Label {
        switch self {
        case .nominative: return ("مرفوع", "Nominative")
        case .accusative: return ("منصوب", "Accusative")
        case .genitive: return ("مجرور", "Genitive")
        case .jussive: return ("مجزوم", "Jussive")
        }
    }
    fileprivate var vowel: Mark {
        switch self {
        case .nominative: return damma
        case .accusative: return fatha
        case .genitive: return kasra
        case .jussive: return sukun
        }
    }
}

private func signOf(_ mark: Mark) -> Label {
    switch mark {
    case damma, dammatan: return ("الضمة الظاهرة", "Visible ḍamma")
    case kasra, kasratan: return ("الكسرة الظاهرة", "Visible kasra")
    case fatha, fathatan: return ("الفتحة الظاهرة", "Visible fatḥa")
    default: return ("السكون", "Sukūn")
    }
}

private let alifSign: Label = ("الألف", "Alif")
private let wawSign: Label = ("الواو", "Wāw")
private let yaSign: Label = ("الياء", "Yāʾ")
private let deletion: Label = ("حذف حرف العلة", "Deletion of the weak final letter")
private let dropNun: Label = ("حذف النون", "Deletion of nūn")
private let spellingWarning: Label = (
    "لا يوافق الرسم العلامة المطلوبة. راجع الحروف قبل قبول القراءة.",
    "The spelling does not fit this inflection. Check the letters before accepting."
)
private let doubleEnding = words("متنبي غني مستعد حق صف أم شر علي ذكي قوي كل رب نص جد فن حب حد عم حي محل بر خط شاب")

private struct Assignment {
    var role: Label
    var state: Case
    var governor: Int?
    var reason: Label
    var uncertain = false
    var local = false
    var alternative: Case?

    init(
        _ role: Label, _ state: Case, _ governor: Int?, _ reason: Label,
        uncertain: Bool = false, local: Bool = false, alternative: Case? = nil
    ) {
        self.role = role
        self.state = state
        self.governor = governor
        self.reason = reason
        self.uncertain = uncertain || alternative != nil
        self.local = local
        self.alternative = alternative
    }
}

private extension Token {
    func noun(_ assignment: Assignment, construct: Bool, lexicalForm: String? = nil) -> Decision {
        let state = assignment.state
        var s = surface
        let solar = article && key.first.map({ sun.contains($0) }) == true
        let lexical = contractedName ? "لَّه" : lexicalForm ?? nominalForms[stem] ?? adjectives[stem]
        if number == .dual && stem.hasSuffix("ت"),
           let feminine = nominalForms[String(stem.dropLast()) + "ة"]
                ?? adjectives[String(stem.dropLast())].map({ $0 + "َة" }) {
            s.apply(String(feminine.dropLast()) + "ت", at: start, inflected: true, solar: solar)
        } else if let lexical {
            s.apply(lexical, at: start, inflected: true, solar: solar)
            if stem.count < key.count && key.hasSuffix("ة") { s.set(end - 1, fatha) }
        }
        if solar { s.double(start) }
        if doubleEnding.contains(stem) { s.double(start + stem.count - 1) }

        var reason = assignment.reason
        var label = state.label
        var carrier: Int? = end
        var sign = signOf(state.vowel)
        var spellingMismatch = false
        let indefinite = !article && !construct && suffix.isEmpty && !assignment.local && key != "الله"
        let diptote = diptotes.contains(key) || isBrokenDiptote
        let ambiguousNumber =
            key.hasSuffix("ين") && source.vowel(end) == nil && source.vowel(end - 1) == nil
            && source.vowel(end - 2) == nil && (number == .dual || number == .masculine)
        if assignment.local {
            label = ("مبني في محل نصب", "Indeclinable in accusative position")
        }
        switch number {
        case .dual, .masculine:
            let dual = number == .dual
            let hasNun = key.hasSuffix("ن")
            let letter = end - (hasNun ? 1 : 0)
            let nominative = state == .nominative || assignment.role.ar == "منادى" && assignment.local
            carrier = letter
            sign = nominative ? (dual ? alifSign : wawSign) : yaSign
            let expected: Character = nominative ? (dual ? "ا" : "و") : "ي"
            spellingMismatch = key.dropLast(hasNun ? 1 : 0).last != expected
            if !spellingMismatch {
                s.set(letter - 1, dual ? fatha : (nominative ? damma : kasra))
                s.set(letter, dual && !nominative ? sukun : nil)
                if hasNun { s.set(end, dual ? kasra : fatha) }
            }
            reason.ar += dual ? " علامة المثنى حرف، وليست حركة النون." : " علامة جمع المذكر السالم حرف، وليست حركة النون."
            reason.en +=
                dual
                ? " The dual is marked by a letter, independently of the nūn vowel."
                : " The sound masculine plural is marked by a letter, independently of the nūn vowel."
        case .fiveNoun where construct || !suffix.isEmpty:
            let expected: Character = state == .nominative ? "و" : state == .accusative ? "ا" : "ي"
            sign = state == .nominative ? wawSign : state == .accusative ? alifSign : yaSign
            spellingMismatch = key.last != expected
            if !spellingMismatch {
                s.set(end - 1, state.vowel)
                s.set(end, nil)
            }
            reason.ar += " يعرب هذا الاسم بالحروف لإضافته."
            reason.en += " As one of the five nouns in construct, it takes a letter as its sign."
        case .simple, .feminine, .fiveNoun:
            if number == .feminine { s.set(end - 2, fatha); s.set(end - 1, nil) }
            if key.hasSuffix("ى") || (key.hasSuffix("ا") && !support) || suffix == "ي" {
                carrier = nil
                sign = (
                    sign.ar.replacingOccurrences(of: "الظاهرة", with: "المقدرة"),
                    sign.en.replacingOccurrences(of: "Visible", with: "Estimated")
                )
                if suffix == "ي" {
                    s.set(end, kasra)
                } else {
                    s.set(end, nil)
                    if key.hasSuffix("ى") { s.set(end - 1, indefinite && !proper ? fathatan : fatha) }
                }
            } else if key.hasSuffix("ي") && !doubleEnding.contains(key) && state != .accusative
                && ["قاضي", "داعي", "راعي", "ساعي", "محامي", "وادي", "هادي"].contains(key)
            {
                carrier = nil
                sign = state == .nominative ? ("الضمة المقدرة", "Estimated ḍamma") : ("الكسرة المقدرة", "Estimated kasra")
                s.set(end - 1, kasra)
                s.set(end, nil)
            } else if indefinite && ["قاض", "داع", "ساع", "راع", "محام", "واد"].contains(key) && state != .accusative {
                carrier = nil
                sign = state == .nominative ? ("الضمة المقدرة", "Estimated ḍamma") : ("الكسرة المقدرة", "Estimated kasra")
                s.set(end, kasratan)
            } else {
                var mark = state.vowel
                if assignment.local { mark = assignment.role.ar == "منادى" ? damma : fatha }
                if number == .feminine && state == .accusative {
                    mark = kasra
                    reason.ar += " ينصب جمع المؤنث السالم بالكسرة نيابة عن الفتحة."
                    reason.en += " The sound feminine plural takes kasra in the accusative."
                } else if state == .genitive && diptote && indefinite {
                    mark = fatha
                    reason.ar += " يجر الممنوع من الصرف بالفتحة إذا تجرد من أل والإضافة."
                    reason.en += " A diptote without the article or a construct complement takes fatḥa in the genitive."
                }
                sign = signOf(mark)
                if indefinite && !diptote {
                    if mark == damma {
                        mark = dammatan
                    } else if mark == kasra {
                        mark = kasratan
                    } else if support || key.hasSuffix("ة") || key.hasSuffix("اء") || key.hasSuffix("أ") || manual == fathatan {
                        mark = fathatan
                    } else if manual == nil {
                        // Most accusative nunation needs a written alif. Never add it here.
                        spellingMismatch = true
                    }
                }
                if support {
                    spellingMismatch = state != .accusative
                    s.set(end + 1, nil)
                }
                if !spellingMismatch { s.set(end, mark) }
            }
        }
        if construct {
            reason.ar += " وهو مضاف فلا ينوّن."
            reason.en += " As the head of a construct, it takes no nunation."
        }
        attachSuffix(&s)
        let pos: Label = adjective ? ("صفة", "Adjective") : proper ? ("اسم علم", "Proper noun") : nounPOS
        var decision = Decision(
            s, pos, assignment.role, label, sign, spellingMismatch ? spellingWarning : reason,
            governor: assignment.governor, carrier: carrier,
            uncertain: assignment.uncertain || spellingMismatch || ambiguousNumber)
        if key == "الله" { decision.linkedReading = true }
        if !s.conflict, let analysis = analyses[stem] {
            decision.root = analysis.0
            decision.pattern = analysis.1
        }
        if ambiguousNumber && !spellingMismatch {
            var other = s
            other.set(end - 2, number == .dual ? kasra : fatha)
            other.set(end - 1, number == .dual ? nil : sukun)
            other.set(end, number == .dual ? fatha : kasra)
            if !other.conflict { decision.alternatives = [other.reading] }
        }
        if let alternative = assignment.alternative, alternative != state, !s.conflict {
            var other = assignment
            other.state = alternative
            other.alternative = nil
            let candidate = noun(other, construct: construct)
            if candidate.state != unknown.ar && candidate.reason != spellingWarning.ar,
                candidate.reading != decision.reading, !decision.alternatives.contains(candidate.reading)
            {
                decision.alternatives.append(candidate.reading)
            }
        }
        return decision
    }

    var isBrokenDiptote: Bool {
        let chars = Array(key)
        // Plural patterns with medial alif and two consonants, or three
        // separated by a long yāʾ. Restrict this to attested plural stems.
        guard chars.count >= 5 && chars[2] == "ا" else { return false }
        return [
            "مساجد", "مدارس", "مصابيح", "مفاتيح", "مكاتب", "حدائق", "رسائل", "مسائل",
            "منازل", "دراهم", "دنانير", "شوارع", "قواعد", "مقاعد", "تماثيل",
        ].contains(key)
    }

    func finite(_ verb: Verb, mood: Case, governor: Int?, connected: Bool, preferActive: Bool) -> (Decision, Bool) {
        let voice = verb.voice(self, preferActive: preferActive)
        var s = surface
        let feminineTa = verb.tense == .past && !verb.subject && key.hasSuffix("ت")
            && Spelling(voice.form).vowel(end-start) == sukun
        let liaison = connected && manual == kasra && (feminineTa || verb.tense == .command)
        s.apply(voice.form, at: start, inflected: liaison || (verb.tense == .present && verb.ending != .five))
        var reason: Label =
            voice.passive
            ? ("حُذف الفاعل وناب عنه المرفوع.", "The passive takes a nominative deputy subject.")
            : ("يدل الفعل على حدث مضى.", "The perfect describes a past event.")
        var sign = noSign
        var carrier: Int?
        var state = fixed
        var mismatch = false
        let pos: Label
        switch verb.tense {
        case .past:
            pos = voice.passive ? ("فعل ماض مبني للمجهول", "Passive perfect") : ("فعل ماض", "Perfect verb")
            sign = signOf(source.vowel(end) ?? Spelling(voice.form).vowel(end - start) ?? fatha)
            if key.hasSuffix("ت") && verb.subject {
                if let supplied = manual, [fatha, kasra, damma].contains(supplied) {
                    s = surface
                    s.apply(String(voice.form.dropLast()) + "ت" + String(supplied), at: start)
                }
                sign = signOf(sukun)
            }
            if feminineTa {
                sign = signOf(fatha)
                if connected && (manual == nil || liaison) {
                    s.set(end, kasra)
                    reason.ar += " وكُسرت تاء التأنيث الساكنة وصلاً لالتقاء الساكنين."
                    reason.en += " A joining kasra on the feminine tāʾ avoids two adjacent vowelless consonants."
                }
            }
            if key.hasSuffix("وا") { sign = signOf(damma) }
            if key.hasSuffix("ى") { sign = ("الفتح المقدر", "Estimated fatḥa") }
        case .command:
            pos = ("فعل أمر", "Imperative")
            reason = ("طلب الفعل من المخاطب.", "The command addresses an understood or attached subject.")
            sign = verb.ending == .deleted ? deletion : verb.ending == .shortened ? dropNun : signOf(sukun)
            if verb.ending == .regular {
                carrier = end
                if connected && (manual == nil || liaison) { s.set(end, kasra) }
            }
        case .present:
            pos = voice.passive ? ("فعل مضارع مبني للمجهول", "Passive imperfect") : ("فعل مضارع", "Imperfect verb")
            state = mood.label
            if mood == .accusative {
                state.en = "Subjunctive"
                reason = ("سبق المضارعَ ناصبٌ.", "A preceding particle puts the imperfect in the subjunctive.")
            } else if mood == .jussive {
                reason = ("وقع المضارع في نطاق جازم.", "The imperfect falls under a jussive governor.")
            } else {
                state.en = "Indicative"
                reason = ("تجرّد المضارع من الناصب والجازم.", "No subjunctive or jussive governor applies.")
            }
            switch verb.ending {
            case .five, .shortened:
                sign = mood == .nominative ? ("ثبوت النون", "Retention of nūn") : dropNun
                mismatch = (verb.ending == .five) != (mood == .nominative)
                if verb.ending == .five { carrier = end }
            case .deleted:
                sign = deletion
                mismatch = mood != .jussive
            case .weak:
                mismatch = mood == .jussive
                if mood == .accusative && !key.hasSuffix("ى") {
                    s.set(end, fatha)
                    carrier = end
                    sign = signOf(fatha)
                } else {
                    sign =
                        mismatch
                        ? deletion
                        : mood == .nominative
                            ? ("الضمة المقدرة", "Estimated ḍamma")
                            : ("الفتحة المقدرة", "Estimated fatḥa")
                }
            case .regular:
                carrier = end
                sign = signOf(mood.vowel)
                if mood == .jussive && connected {
                    s.set(end, manual == sukun ? sukun : kasra)
                    reason.ar += " ويُكسر الساكن وصلاً للتخلص من التقاء الساكنين."
                    reason.en += " A linking kasra avoids two adjacent vowelless consonants in connected speech."
                } else {
                    s.set(end, mood.vowel)
                }
            }
        }
        attachSuffix(&s)
        var result = Decision(
            s, pos, pos, state, sign, mismatch ? spellingWarning : reason,
            governor: governor, carrier: carrier, uncertain: voice.uncertain || mismatch)
        result.root = verb.root
        if voice.passive {
            if verb.tense == .past && key.count == 3 && verb.pattern != nil {
                result.pattern = verb.pattern == "فَعَّلَ" ? "فُعِّلَ" : "فُعِلَ"
            } else if verb.tense == .present && verb.pattern != nil {
                result.pattern = "يُفْعَلُ"
            }
        } else {
            result.pattern = verb.pattern
        }
        return (result, voice.passive)
    }
}

private let subjectRole: Label = ("فاعل", "Subject")
private let deputyRole: Label = ("نائب فاعل", "Passive subject")
private let objectRole: Label = ("مفعول به", "Direct object")
private let topicRole: Label = ("مبتدأ", "Topic")
private let predicateRole: Label = ("خبر", "Predicate")
private let adjectiveRole: Label = ("نعت", "Attributive adjective")
private let genitiveRole: Label = ("اسم مجرور", "Object of a preposition")
private let constructRole: Label = ("مضاف إليه", "Construct complement")
private let relativeRole: Label = ("اسم موصول", "Relative pronoun")
private let questionRole: Label = ("اسم استفهام", "Interrogative")
private let negativeRole: Label = ("حرف نفي", "Negation particle")
private let topicReason: Label = ("ابتدئ به الكلام للإخبار عنه.", "The nominal clause starts with its topic.")
private let prepReason: Label = ("جرّه حرف الجر.", "A preposition governs the genitive.")
private let possessionReason: Label = ("أضيف إليه الاسم السابق.", "It completes the preceding construct.")
private let deputyReason: Label = (
    "ناب عن الفاعل بعد الفعل المبني للمجهول.", "It takes the subject position after a passive verb."
)
private let objectReason: Label = ("وقع عليه فعل الفاعل.", "It receives the action of the transitive verb.")
private let times = words("يوم أسبوع شهر سنة عام ليلة صباح مساء ظهر فجر ساعة مرة")
private let adverbs = words("عند فوق تحت بين قبل بعد أمام خلف مع")
private let feminineNouns = words("أم أخت بنت شمس نفس دار أرض يد عين نار مريم زينب هند سعاد ليلى سلمى")
private let nonHumanPlurals = words(
    "كتب بيوت أبواب أشجار أنهار أقلام مساجد مدارس مصابيح مفاتيح مكاتب حدائق رسائل مسائل منازل شوارع مقاعد تماثيل")
private let humanPlurals = words("طلاب رجال أطفال تلاميذ أصدقاء أولاد")
private let humanFeminineStems = words("طالب معلم مهندس مسلم عامل موظف كاتب طبيب تلميذ زائر زميل متدرب")
private let quantities = words("عشر عشرون عشرين ثلاثون ثلاثين أربعون أربعين خمسون خمسين مئة ألف كم")
private let homographs: [String: [String]] = [
    "كتب": ["كَتَبَ", "كُتُبٌ", "كُتِبَ"],
    "علم": ["عِلْمٌ", "عَلَمٌ", "عَلِمَ", "عَلَّمَ", "عُلِمَ"],
    "من": ["مَنْ", "مِنْ"],
    "إن": ["إِنَّ", "إِنْ"],
    "أن": ["أَنَّ", "أَنْ"],
    "طلب": ["طَلَبَ", "طَلَبُ", "طُلِبَ"],
    "كل": ["كُلُّ", "كُلَّ", "كُلِّ", "كُلْ"],
]

private struct Frame {
    let index: Int
    let passive: Bool
    var needsSubject: Bool
    var objects: Int
    let total: Int
    var alternateObject = false
}

/// Only the licensed predicates carry a mood. A second, unrelated verb
/// elsewhere in the window must never become a consequence by counting.
private struct Condition {
    let particle: Int
    let protasis: Int
    let consequence: Int?
    let linkedAnswer: Int?

    func governs(_ i: Int) -> Bool { i == protasis || i == consequence }
    var hasAnswer: Bool { consequence != nil || linkedAnswer != nil }
}

private struct Mood {
    let state: Case
    let particle: Int
    let target: Int
}

private enum Gap {
    case personal, nonPersonal
}

private struct Clause {
    var frame: Frame?
    var topic: Int?
    var operatorIndex: Int?
    var particle = ""
    var predicatePending = false
    var prep: Int?
    var possessor: Int?
    var mood: Mood?
    var conditional: Condition?
    var gap: Gap?
    var oath: Int?
    var frontedObject: Int?
    var pendingCoordination: Int?
    var vocative: Int?
    var exception: Int?
    var negated = false
    var fronted: Int?
    var existential: Int?
}

private struct Parser {
    var tokens: [Token]
    let pending: Bool
    var results = [Decision]()
    var assignments = [Int: Assignment]()
    var clause = Clause()
    var parents = [(clause: Clause, head: Int?)]()
    var lastNoun: Int?

    mutating func run() -> [Decision] {
        results.reserveCapacity(tokens.count)
        for i in tokens.indices where tokens[i].verb == nil {
            if let inferred = unlistedVerb(at: i) { tokens[i].verb = inferred }
        }
        adjustInflectedVerbs()
        for (i, token) in tokens.enumerated() {
            guard token.source.valid, token.source.marks.count <= 128 else {
                var untouched = Decision(token.surface, unknown, unknown, unknown, unknown, review, uncertain: true)
                untouched.reading = token.raw
                results.append(untouched)
                clause = Clause()
                lastNoun = nil
                parents.removeAll(keepingCapacity: true)
                continue
            }
            let next = tokenAt(i + 1)
            let after = next == nil ? nil : tokenAt(i + 2)
            var result = analyze(i, token, next: next, after: after)
            let prefix = (token.conjunction ? 1 : 0) + (token.attachedPrep ? 1 : 0)
            var cuts: [Int] = []
            if token.conjunction { cuts.append(1) }
            if token.attachedPrep { cuts.append(prefix) }
            if token.article { cuts.append(token.start) }
            if !token.suffix.isEmpty { cuts.append(token.source.marks.count - token.suffix.count) }
            result.cuts = Set((result.cuts + (result.boundImperfect ? [] : cuts)).filter { $0 > 0 && $0 < token.source.marks.count }).sorted()
            results.append(result)
        }
        return results
    }

    func tokenAt(_ i: Int) -> Token? {
        guard tokens.indices.contains(i), tokens[i].source.valid, tokens[i].source.marks.count <= 128 else {
            return nil
        }
        return tokens[i]
    }

    /// Recognize a fully evidenced regular pattern, never a root. For a
    /// perfect, vowel shape alone is not enough (e.g. حَجَرَ in construct).
    /// For an imperfect, require a governor and the internal stem vowels.
    func unlistedVerb(at i: Int) -> Verb? {
        guard let t = tokenAt(i), t.simpleWord, !t.tanwin else { return nil }
        // A lexical noun must not suppress an evidenced finite homograph.
        // خُبْز and خَبَزَ have the same letters but distinct internal vowels.
        let rulesOutNoun = nominalForms[t.key].map {
            !t.source.matches(Spelling($0), at: t.start, ignoringLast: true)
        } == true
        guard (!t.nominal && !known(t.key)) || rulesOutNoun,
            t.key.count == 3 || t.key.count == 4,
            let first = t.source.vowel(t.start), let middle = t.source.vowel(t.end - 1),
            [fatha, kasra, damma].contains(middle),
            !t.source.marks[t.start...t.end].contains(where: { $0.contains(shadda) }),
            !t.key.suffix(3).contains(where: { "اويىءأإؤئآة".contains($0) })
        else { return nil }
        let preceding = tokenAt(i - 1)
        if let preceding, preceding.simpleWord && prepositions[preceding.key] != nil { return nil }
        let form = String(t.raw.dropFirst(t.start))
        func argument(_ offset: Int) -> CaseEvidence? {
            guard let arg = tokenAt(i + offset), !arg.conjunction && !arg.attachedPrep,
                arg.finiteCandidate == nil && (arg.nominal || arg.tanwin) else { return nil }
            return arg.caseEvidence
        }
        let a = argument(1)
        let b = argument(2)
        let pair = (a?.admits(.nominative) == true && (b == .accusative || b == .oblique))
            || ((a == .accusative || a == .oblique) && b == .nominative)
        if t.key.count == 3 {
            guard first == fatha && t.manual == fatha && pair else { return nil }
            return Verb(form, .past, 1, pattern: "فَع" + String(middle) + "لَ", inferred: true)
        }
        guard let preceding, preceding.simpleWord, !t.conjunction,
            ["لم", "لن", "لكي", "كي"].contains(preceding.key),
            let prefix = t.key.first, "أنيت".contains(prefix), t.source.vowel(t.start + 1) == sukun,
            first == fatha || (first == damma && middle == fatha)
        else { return nil }
        let passive = first == damma
        let subject = prefix == "أ" || prefix == "ن"
        let hasObject = pair || a == .accusative || a == .oblique
        return Verb(form, .present, passive || hasObject ? 1 : 0, subject: subject,
                    passive: passive ? form : nil, inferred: true)
    }

    /// Distinguish كتبتُ from كتبتِ الطالبةُ ... using two independent
    /// argument slots. A single following feminine object is insufficient.
    mutating func adjustInflectedVerbs() {
        for i in tokens.indices {
            let t = tokens[i]
            // كُلّ (a quantifier in construct) and كُلْ (an imperative)
            // coincide only when both shadda and the vowel are absent.
            if t.key == "كل", t.manual != sukun, t.source.valid {
                let next = tokenAt(i+1)
                let linkedCommand = i == 0 && t.manual == kasra && next?.article == true
                    && !t.source.marks[t.end].contains(shadda)
                let nominal = next.map { n in
                    n.nominal && n.caseEvidence.admits(.genitive)
                    && (!n.article || !["خبز", "طعام", "تمر", "تفاحة", "عنب", "سمك"].contains(n.key)
                         || tokenAt(i+2)?.adjective == true)
                } == true
                if !linkedCommand && (!t.suffix.isEmpty || t.source.marks[t.end].contains(shadda)
                      || t.manual != nil || i > 0 || nominal) {
                    tokens[i].verb = nil
                }
            }
            if t.independent, ["اجتهدوا", "اجتهدا"].contains(t.key) {
                let form = t.key.hasSuffix("وا") ? "اِجْتَهِدُوا" : "اِجْتَهِدَا"
                let afterAddress = tokens[max(0,i-4)..<i].contains(where: { $0.key == "يا" && $0.simpleWord })
                if (afterAddress || t.source.vowel(t.start+3) == kasra),
                   t.source.matches(Spelling(form), at: t.start) {
                    tokens[i].verb = Verb(form, .command, 0, subject: true, ending: .shortened)
                }
            }
            if t.key.hasSuffix("ت"), t.suffix.isEmpty, t.verb?.tense == .past, t.verb?.subject == true,
               t.source.vowel(t.end - 1) == nil, t.manual == nil, t.key.count > 2,
               let v = verbs[String(t.key.dropLast())], v.tense == .past, !v.subject, v.objects == 1,
               let subject = tokenAt(i+1), subject.article, !subject.attachedPrep, !subject.conjunction,
               subject.key.hasSuffix("ة"), subject.caseEvidence.admits(.nominative),
               let patient = tokenAt(i+2), patient.nominal, !patient.conjunction, !patient.attachedPrep,
               !patient.adjective, patient.caseEvidence.admits(.accusative),
               patient.definite || patient.support || patient.caseEvidence == .accusative {
                tokens[i].verb = Verb(v.form + "تْ", .past, 1, root: v.root)
            }
            // A specification following a complete change-of-state predicate
            // may have the same spelling as a dual verb, e.g. عِلْمًا.
            if i >= 2, t.key.hasSuffix("ا"), t.suffix.isEmpty, !t.article, !t.conjunction,
               ["ازداد", "امتلأ"].contains(tokens[i-2].key), tokens[i-1].nominal,
               let word = nominalForms[String(t.key.dropLast())],
               t.source.matches(Spelling(word), at: t.start, ignoringLast: true),
               t.source.vowel(t.end) == nil, t.source.vowel(t.end-1) == nil || t.source.vowel(t.end-1) == fathatan {
                tokens[i].verb = nil
                tokens[i].stem = String(t.key.dropLast())
                tokens[i].support = true
                tokens[i].end = t.source.marks.count-2
            }
        }
    }

    func isVerb(_ token: Token, at i: Int) -> Bool {
        guard token.finiteCandidate != nil else { return false }
        if clause.prep != nil || clause.possessor != nil { return false }
        // In an open object slot a known verbal noun followed by its
        // complement can complete the first verb. An explicitly marked
        // second predicate is independent of that preference.
        if let frame = clause.frame, !frame.needsSubject, frame.objects > 0,
           !token.conjunction, let noun = nominalForms[token.key],
           token.source.matches(Spelling(noun), at: token.start, ignoringLast: true),
           token.caseEvidence.admits(.accusative) {
            if !token.suffix.isEmpty { return false }
            if let next = tokenAt(i+1), next.article, !next.conjunction,
               !next.attachedPrep, next.caseEvidence.admits(.genitive) { return false }
        }
        if clause.operatorIndex != nil && !clause.predicatePending, let form = nominalForms[token.key],
            token.source.matches(Spelling(form), at: token.start, ignoringLast: true)
        {
            return false
        }
        if knownNoun(token.key) && token.source.vowel(token.start) == nil,
            let next = tokenAt(i + 1), next.adjective && !next.article && !next.support
        {
            return false
        }
        return true
    }

    func constructHead(_ t: Token, next: Token?, after: Token?) -> Bool {
        guard t.canPossess, let next, !next.conjunction, !next.attachedPrep else { return false }
        if next.independent && next.key == "أن" && adverbs.contains(t.key) { return true }
        guard next.caseEvidence.admits(.genitive) else { return false }
        if next.article { return !t.proper && (t.nominal || adverbs.contains(t.key)) }
        if next.proper { return t.nominal && !t.adjective }
        if next.finiteCandidate != nil {
            guard ["طالب", "صاحب", "كل", "بعض", "كتاب", "باب"].contains(t.key),
                  let form = nominalForms[next.key], next.source.matches(Spelling(form), at: next.start, ignoringLast: true),
                  next.manual == kasratan || next.manual == kasra || after?.adjective == true
                    || (clause.existential != nil && after == nil) else { return false }
            return true
        }
        guard next.nominal, !next.adjective, demonstratives[next.key] == nil, pronouns[next.key] == nil else { return false }
        return t.number == .fiveNoun || adverbs.contains(t.key) || next.manual == kasratan
            || next.manual == kasra || !next.suffix.isEmpty || after?.article == true
            || ["كل", "بعض", "غير", "ابن", "صاحب", "مدير", "باب", "كتاب", "طالب", "قلم", "بيت"].contains(t.key)
    }

    func fixedWord(
        _ token: Token, _ form: String, _ role: Label, pos: Label = particlePOS,
        state: Label = noRole, reason: Label = fixed, governor: Int? = nil
    ) -> Decision {
        var s = token.surface
        s.apply(form, at: token.start)
        token.attachSuffix(&s)
        return Decision(s, pos, role, state, noSign, reason, governor: governor)
    }

    func ambiguous(_ t: Token, choices: [String]) -> Decision {
        var readings = [String]()
        for choice in choices where t.source.matches(Spelling(choice), at: t.start) {
            var s = t.surface
            s.apply(choice, at: t.start)
            if !s.conflict { readings.append(s.reading) }
        }
        var d = Decision(t.surface, unknown, unknown, unknown, unknown, review, uncertain: true)
        if let first = readings.first { d.reading = first }
        d.alternatives = readings.filter { $0 != d.reading }
        return d
    }

    func localCase(_ state: Case) -> Label {
        switch state {
        case .nominative: return ("مبني في محل رفع", "Indeclinable in nominative position")
        case .accusative: return ("مبني في محل نصب", "Indeclinable in accusative position")
        default: return ("مبني في محل جر", "Indeclinable in genitive position")
        }
    }

    /// Look through nominal arguments and prepositional phrases, but stop
    /// at a new operator, relative clause, conjunction or unknown word.
    func condition(at i: Int, explicit: Bool) -> Condition? {
        guard let first = tokenAt(i + 1), !first.conjunction else { return nil }
        let negated = first.simpleWord && ["لم", "لا"].contains(first.key)
        let start = i + (negated ? 2 : 1)
        guard let head = tokenAt(start), !head.conjunction, let verb = head.finiteCandidate,
            verb.tense != .command, explicit || verb.tense == .past || head.canBeJussive
        else { return nil }
        var answer: Int?
        var linkedAnswer: Int?
        for j in (start + 1)..<min(tokens.count, start + 10) {
            guard let t = tokenAt(j) else { break }
            if t.conjunction {
                // A response introduced by فـ can have its own operator
                // or be nominal. Its verb does not inherit a jussive.
                if t.source.bare.first == "ف" && t.independent,
                    pronouns[t.key] != nil || accusatives[t.key] != nil || t.verb?.tense == .command
                        || ["لن", "لم", "قد", "سوف"].contains(t.key)
                {
                    linkedAnswer = j
                }
                break
            }
            if let candidate = t.finiteCandidate {
                if candidate.tense == .past || t.canBeJussive { answer = j }
                break
            }
            if t.independent && prepositions[t.key] != nil { continue }
            if t.independent && (relatives[t.key] != nil || conjunctions[t.key] != nil
                || accusatives[t.key] != nil || copulas[t.key] != nil || particles[t.key] != nil) { break }
            if !t.nominal && !t.tanwin && t.manual == nil { break }
        }
        return Condition(particle: i, protasis: start, consequence: answer, linkedAnswer: linkedAnswer)
    }

    func containsRestriction(after i: Int) -> Bool {
        for j in (i + 1)..<min(tokens.count, i + 8) {
            guard let t = tokenAt(j), !t.conjunction else { break }
            if t.simpleWord && t.key == "إلا" { return true }
            if t.simpleWord && (conjunctions[t.key] != nil || relatives[t.key] != nil
                || accusatives[t.key] != nil || subjunctives[t.key] != nil) { break }
            if !t.nominal && t.finiteCandidate == nil && !known(t.key) && t.manual == nil { break }
        }
        return false
    }

    mutating func relative(_ i: Int, _ t: Token, form: String, free: Bool) -> Decision {
        let assignment: Assignment
        if !free, let head = lastNoun, head == i - 1, let prior = assignments[head] {
            assignment = Assignment(relativeRole, prior.state, head, prior.reason)
        } else {
            assignment = assign(i, t, construct: false, next: tokenAt(i + 1))
            assignments[i] = assignment
            lastNoun = i
        }
        parents.append((clause, lastNoun))
        clause = Clause()
        clause.gap = t.key == "ما" ? .nonPersonal : .personal
        lastNoun = nil
        return fixedWord(
            t, form, relativeRole, pos: nounPOS, state: localCase(assignment.state),
            reason: ("تُتمّ صلة الموصول معناه، ولا تغيّر موقعه في الجملة الأصلية.",
                     "The relative clause completes the pronoun's meaning without changing its outer case."),
            governor: assignment.governor)
    }

    /// A preceding preposition or an open object slot supports a free
    /// relative. Neither that slot nor a negation may leak into its clause.
    mutating func manOrMa(_ i: Int, _ t: Token, next: Token?) -> Decision? {
        let man = t.key == "من"
        let initial = t.source.vowel(t.start)
        if man && initial == kasra && !t.attachedPrep { return nil }
        let beforeRelative = next.map { $0.simpleWord && relatives[$0.key] != nil } == true
        let beforeArticle = (next?.article == true || beforeRelative) && next?.attachedPrep == false && next?.conjunction == false
        let form = man ? (beforeArticle && t.manual != sukun ? "مَنِ" : "مَنْ") : "مَا"
        let verbal = next?.finiteCandidate != nil
        if man && (t.attachedPrep || clause.prep != nil), let next, next.simpleWord,
            demonstratives[next.key] != nil || pronouns[next.key] != nil
        {
            let preposition = clause.prep
            clause.prep = nil
            clause.fronted = i
            return fixedWord(t, form, questionRole, pos: nounPOS, state: localCase(.genitive),
                             reason: ("دخل حرف الجر على اسم الاستفهام.", "The preposition governs the interrogative pronoun."),
                             governor: preposition)
        }
        if t.attachedPrep || clause.prep != nil || (verbal && (clause.frame?.objects ?? 0) > 0) {
            return relative(i, t, form: form, free: true)
        }
        if !man && (containsRestriction(after: i) || next.flatMap { copulas[$0.key] } != nil || next?.key == "زالت") {
            clause.negated = true
            return fixedWord(t, form, negativeRole, reason: (
                "دلّ السياق على نفي ما بعدها.", "The construction negates the following statement."))
        }
        if let span = condition(at: i, explicit: false), span.hasAnswer {
            clause.conditional = span
            clause.gap = man ? .personal : .nonPersonal
            return fixedWord(t, form, ("اسم شرط جازم", "Conditional pronoun"), pos: nounPOS, state: fixed,
                             reason: ("يربط فعل الشرط بجوابه.", "It links the condition to its consequence."))
        }
        if let next, !verbal,
            (next.simpleWord && (pronouns[next.key] != nil || demonstratives[next.key] != nil || beforeRelative))
                || next.caseEvidence == .nominative || (man && (initial == fatha || t.manual == kasra) && next.article)
        {
            clause.fronted = i
            return fixedWord(t, form, questionRole, pos: nounPOS, state: localCase(.nominative),
                             reason: ("يُسأل به عن هوية المذكور.", "It asks for the identity of the following referent."))
        }
        if man && !verbal && initial != fatha { return nil }
        if man {
            clause.gap = .personal
            var d = fixedWord(
                t, form, ("اسم استفهام أو اسم موصول", "Interrogative or relative pronoun"),
                pos: nounPOS, state: fixed, reason: review)
            d.uncertain = true
            if initial == nil, let next, nominalAfterMin(next, at: i + 1) != nil {
                let prep = fixedWord(t, "مِنْ", ("حرف جر", "Preposition"))
                if !prep.uncertain { d.alternatives = [prep.reading] }
            }
            return d
        }
        // ما has the same spelling as a negative particle and a pronoun.
        // Without a question mark or a governing slot we cannot decide.
        var d = fixedWord(t, form, unknown, pos: unknown, state: unknown, reason: (
            "تحتمل «ما» النفي أو الاستفهام أو الوصل، ولا تكفي القرائن لترجيح وجه.",
            "Mā could negate a statement, introduce a question or head a relative clause. More context is needed."))
        d.uncertain = true
        return d
    }

    func nominalAfterMin(_ t: Token, at i: Int) -> String? {
        guard let form = nominalForms[t.key], t.caseEvidence.admits(.genitive),
            t.source.matches(Spelling(form), at: t.start, ignoringLast: true) else { return nil }
        let construct = constructHead(t, next: tokenAt(i + 1), after: tokenAt(i + 2))
        let d = t.noun(Assignment(genitiveRole, .genitive, i - 1, prepReason), construct: construct)
        return d.uncertain ? nil : d.reading
    }

    /// Do not manufacture a gender for an unknown head. Visible feminine
    /// and number endings, attested noun classes and case still eliminate
    /// many impossible attachments, including in a longer construct chain.
    func admitsModifier(_ modifier: Token, of head: Token) -> Bool {
        let feminine = modifier.key.hasSuffix("ة") || modifier.number == .feminine
            || (modifier.number == .dual && modifier.stem.hasSuffix("ت"))
        if nonHumanPlurals.contains(head.key) { return feminine && modifier.number == .simple }
        if humanPlurals.contains(head.key) { return modifier.number == .masculine }
        switch head.number {
        case .dual:
            return modifier.number == .dual && head.stem.hasSuffix("ت") == feminine
        case .masculine: return modifier.number == .masculine
        case .feminine:
            if humanFeminineStems.contains(head.stem) { return modifier.number == .feminine }
            return modifier.number == .feminine || (modifier.number == .simple && feminine)
        case .simple, .fiveNoun:
            if head.key.hasSuffix("ة") || feminineNouns.contains(head.key) { return feminine }
            if knownNoun(head.key) || head.number == .fiveNoun { return !feminine && modifier.number == .simple }
            return true
        }
    }

    func modifier(_ t: Token, head: Int, prior: Assignment) -> Assignment {
        var choices: [(index: Int, state: Case)] = []
        var index = head
        while let candidate = assignments[index] {
            if admitsModifier(t, of: tokens[index]) && t.caseEvidence.admits(candidate.state) {
                choices.append((index, candidate.state))
            }
            guard candidate.role.ar == constructRole.ar, let host = candidate.governor, host < index else { break }
            index = host
        }
        guard let target = choices.first else {
            return Assignment(adjectiveRole, prior.state, head, (
                "لا تتفق قرائن المطابقة والإعراب على منعوت واحد. راجع النعت.",
                "Case and agreement do not support the same head. Review the modifier."), uncertain: true)
        }
        let alternative = choices.first(where: { $0.state != target.state })?.state
        let reason: Label = choices.count > 1
            ? ("يحتمل النعت أكثر من منعوت في الإضافة، ويتبع المختار في إعرابه.",
               "More than one noun in the construct can take this adjective. Its case follows the chosen head.")
            : ("يتبع النعت منعوته في الإعراب والمطابقة.", "The adjective agrees with its head in case and form.")
        return Assignment(adjectiveRole, target.state, target.index, reason,
                          uncertain: choices.count > 1, alternative: alternative)
    }

    /// Only adjacent, compatible imperfects can inherit a governor through
    /// coordination. An overt indicative, a new particle or a past verb wins.
    func coordinatedMood(_ i: Int, _ t: Token) -> Mood? {
        guard t.verb?.tense == .present else { return nil }
        let previous: Int
        if t.conjunction && t.source.bare.first == "و" {
            previous = i - 1
        } else if let link = tokenAt(i - 1), link.simpleWord && ["و", "أو"].contains(link.key) {
            previous = i - 2
        } else { return nil }
        guard let first = tokenAt(previous), first.verb?.tense == .present,
            let op = results[previous].governor, let particle = tokenAt(op),
            jussives[particle.key] != nil || subjunctives[particle.key] != nil || particle.key == "لا"
        else { return nil }
        let state: Case
        if results[previous].state == Case.jussive.label.ar && t.canBeJussive {
            state = .jussive
        } else if results[previous].state == Case.accusative.label.ar,
            t.manual == nil || t.manual == fatha, t.verb?.ending != .five, t.verb?.ending != .deleted
        {
            state = .accusative
        } else { return nil }
        return Mood(state: state, particle: op, target: i)
    }

    private enum VerbLam {
        case command, purpose, denial, emphasis

        var mood: Case {
            switch self {
            case .command: return .jussive
            case .purpose, .denial: return .accusative
            case .emphasis: return .nominative
            }
        }

        var evidence: (Label, String) {
            switch self {
            case .command:
                return (("جزمت لام الأمر الفعل المضارع.",
                         "The prefixed command lām puts the imperfect in the jussive."), "65:7")
            case .purpose:
                return (("اللام لام التعليل، ونُصب المضارع بأن مضمرة بعدها لبيان الغاية.",
                         "The lām expresses purpose. An understood an governs the subjunctive verb."), "16:44")
            case .denial:
                return (("هذه لام الجحود بعد كون منفي. نُصب المضارع بأن مضمرة وجوبًا.",
                         "Lām strengthens a negated copula. An obligatorily implicit an governs the subjunctive."), "8:33")
            case .emphasis:
                return (("اللام المزحلقة في خبر إنّ للتوكيد، ولا تنصب ولا تجزم. بقي المضارع مرفوعًا.",
                         "Emphatic lām in the predicate of inna leaves the verb indicative."), "16:124")
            }
        }
    }

    /// Resolve only a known imperfect following a bound lām. The lām and
    /// any preceding conjunction count toward the original letter offsets.
    /// The implied particle أن cannot be assigned a printed word index.
    private mutating func boundLam(_ i: Int, _ token: Token, next: Token?, after: Token?) -> Decision? {
        let bare = token.source.bare
        let joined = bare.hasPrefix("ول") || bare.hasPrefix("فل")
        let l = joined ? 1 : 0
        guard (joined || bare.hasPrefix("ل")), bare.count >= l+4,
              !knownNoun(bare), verbs[bare] == nil, !token.tanwin else { return nil }
        let host = Token(String(token.raw.dropFirst(l+1)), baseline: "")
        guard host.independent, !host.conjunction, let verb = host.finiteCandidate,
              verb.tense == .present, !verb.inferred, verb.root != "كون",
              !knownNoun(host.key) else { return nil }
        if !host.suffix.isEmpty {
            guard host.suffix != "ي", verb.objects > 0, !verb.voice(host, preferActive: true).passive
            else { return nil }
        }

        let kind: VerbLam
        var topic: Int?
        let afterThen = i > 0 && tokens[i-1].key == "ثم"
        if !joined, let op = clause.operatorIndex, clause.predicatePending, clause.topic == i-1 {
            if clause.particle == "إن" {
                kind = .emphasis
            } else if clause.particle == "كان", op > 0,
                      (tokens[op-1].key == "ما" && ["كان", "كانت"].contains(tokens[op].key))
                       || (tokens[op-1].key == "لم" && ["يكن", "تكن"].contains(tokens[op].key)) {
                kind = .denial
            } else { return nil }
            topic = i-1
        } else if !joined, let frame = clause.frame, !frame.needsSubject, !frame.passive,
                  frame.objects == 0, frame.index == i-1 || frame.index == i-2,
                  ["جاء", "جاءت", "جئت", "أتى", "حضر", "خرج", "ذهب", "ذهبت", "يذهب", "يأتي",
                   "سافر", "سافرت", "اجتهد", "اجتهدت", "جلس", "جلست", "عاد", "انطلق"].contains(tokens[frame.index].key) {
            kind = .purpose
            topic = i-1
        } else if i == 0 || afterThen || (joined && token.source.vowel(l) == sukun) {
            if !joined && i == 0 && host.manual == fatha && token.source.vowel(l) == kasra {
                kind = .purpose
            } else {
                kind = .command
            }
        } else { return nil }

        let written = token.source.vowel(l)
        let still = kind == .command && ((joined && written != kasra) || (afterThen && written == sukun))
        let prefix = (joined ? (bare.first == "و" ? "وَ" : "فَ") : "")
            + (kind == .emphasis ? "لَ" : still ? "لْ" : "لِ")
        let expected = Spelling(prefix)
        var cuts = joined ? [1, 2] : [1]
        if !host.suffix.isEmpty { cuts.append(l + host.end + 2) }
        clause = Clause()
        clause.topic = topic
        lastNoun = nil
        var d = predicate(i, host, verb: verb, next: next, after: after, boundMood: kind.mood)
        guard token.source.matches(expected, at: 0), d.state == kind.mood.label.ar,
              d.reason != spellingWarning.ar else {
            clause = Clause()
            var conflict = Decision(Surface(token.source, token.source), ("فعل مضارع", "Imperfect verb"),
                unknown, unknown, unknown,
                ("لا يوافق الضبط أو الرسم وجه اللام المقترح. حُفظت الكلمة كما كُتبت.",
                 "The supplied vowels or spelling do not fit the proposed lām. The original word is unchanged."),
                uncertain: true)
            conflict.cuts = cuts
            conflict.linkedReading = true
            return conflict
        }
        let (explanation, illustration) = kind.evidence
        d.reason = explanation.ar
        d.reasonEN = explanation.en
        if !host.suffix.isEmpty {
            d.reason += " الضمير المتّصل في محل نصب مفعول به."
            d.reasonEN += " The attached pronoun is the direct object."
        } else if kind == .command && d.sign == signOf(sukun).ar && next?.beginsWithWasl == true && host.manual != sukun {
            d.reason += " الكسرة للوصل والتخلّص من التقاء الساكنين، وعلامة الجزم السكون."
            d.reasonEN += " The linking kasra avoids two consecutive vowelless consonants. Sukūn remains the sign."
        }
        d.illustrationIDs = [illustration]
        d.reading = prefix + d.reading
        d.carrier = d.carrier.map { $0+l+1 }
        d.cuts = cuts
        d.alternatives = d.alternatives.map { prefix + $0 }
        d.governor = nil
        d.linkedReading = true
        d.boundImperfect = true
        if !joined, i == 0, next == nil, host.manual == nil, verb.ending == .regular {
            let alternative = host.finite(verb, mood: .accusative, governor: nil,
                                          connected: false, preferActive: true).0
            if alternative.state == "منصوب" {
                d.alternatives.append(prefix + alternative.reading)
                d.uncertain = true
                d.reason += " وقد تكون لام التعليل في سياق سابق لم يظهر هنا، فيُنصب الفعل."
                d.reasonEN += " With omitted preceding context it could express purpose and take the subjunctive."
            }
        }
        return d
    }

    mutating func predicate(_ i: Int, _ t: Token, verb: Verb, next: Token?, after: Token?,
                            boundMood: Case? = nil) -> Decision {
        let coordinated = coordinatedMood(i, t)
        let sharedTopic = t.conjunction && clause.frame?.index == i - 1 ? clause.topic : nil
        if t.conjunction {
            clause = Clause()
            clause.topic = sharedTopic
        }
        let condition = clause.conditional
        let conditional = condition?.governs(i) == true ? condition?.particle : nil
        let governed = clause.mood?.target == i ? clause.mood : coordinated
        let governor = governed?.particle ?? conditional
        let mood: Case = boundMood ?? governed?.state ?? (conditional != nil ? .jussive : .nominative)
        let connected = next?.beginsWithWasl == true && t.suffix.isEmpty
        let nextArgument = next.flatMap { word -> Token? in
            guard !word.attachedPrep && !word.conjunction && word.finiteCandidate == nil,
                word.nominal || word.tanwin || word.manual != nil else { return nil }
            return word
        }
        let explicitSubject = nextArgument?.caseEvidence == .nominative
        let explicitObject = nextArgument?.caseEvidence == .accusative || nextArgument?.caseEvidence == .oblique
        let topic = clause.topic != nil && clause.frame == nil
        let paired = nextArgument != nil && after?.nominal == true && after?.attachedPrep == false
            && after?.adjective == false && after?.conjunction == false && after?.finiteCandidate == nil
            && (explicitSubject || after?.caseEvidence == .accusative || after?.caseEvidence == .nominative
                || (nextArgument?.definite == true && after?.definite == true && after?.proper == false))
        let preferActive = !t.suffix.isEmpty || (verb.objects == 1 && (explicitObject || paired || clause.frontedObject != nil))
        let (finite, passive) = t.finite(verb, mood: mood, governor: governor, connected: connected, preferActive: preferActive)
        var decision = finite
        // The wāw of the hollow verb يكون drops in the jussive.
        // The grammatical sign remains sukūn on the nūn, even in liaison.
        if verb.root == "كون" && verb.tense == .present && t.suffix.isEmpty {
            let shortened = t.key.count == 3
            let fits = shortened == (mood == .jussive)
            clause = Clause()
            lastNoun = nil
            if !fits {
                decision.reading = t.raw
                decision.uncertain = true
                decision.reason = spellingWarning.ar
                decision.reasonEN = spellingWarning.en
                decision.carrier = nil
                decision.sign = unknown.ar
                decision.signEN = unknown.en
                decision.linkedReading = true
                return decision
            }
            clause.operatorIndex = i
            clause.particle = "كان"
            clause.predicatePending = verb.subject || topic
            if clause.predicatePending { clause.topic = i }
            decision.pos = "فعل مضارع ناسخ"
            decision.posEN = "Imperfect copula"
            decision.role = "فعل ناسخ"
            decision.roleEN = "Copular verb"
            decision.linkedReading = true
            if !decision.uncertain {
                decision.reason += " يرفع اسمَه وينصب خبرَه."
                decision.reasonEN += " The subject of kāna is nominative and its predicate is accusative."
            }
            return decision
        }
        if conditional != nil && verb.tense == .past && !decision.uncertain {
            decision.reason = "الفعل الماضي مبني، وجاء في محل جزم في أسلوب الشرط."
            decision.reasonEN = "The perfect retains its fixed form in a jussive position within the conditional."
        }
        if coordinated != nil && !decision.uncertain {
            decision.reason = "عُطف المضارع على مضارع سبقه، فتبعه في إعرابه."
            decision.reasonEN = "The coordinated imperfect shares the preceding verb's mood."
        }
        let linkedObject = !passive && verb.objects > 0 && clause.gap != nil && t.suffix.isEmpty
            && (explicitSubject || verb.subject || (clause.gap == .nonPersonal && !explicitObject))
        let prohibited = governed.map { results[$0.particle].role == "لا الناهية" } == true && t.key.first == "ت"
        let implicitSubject = (topic || prohibited || clause.gap != nil || condition?.consequence == i)
            && !linkedObject && !explicitSubject && (t.suffix.isEmpty || boundMood != nil)
        let hasSubject = verb.subject || implicitSubject
        let objectTaken = linkedObject || clause.frontedObject == i
        let slots = verb.objects - (passive ? 1 : 0) - (t.suffix.isEmpty ? 0 : 1) - (objectTaken ? 1 : 0)
        clause.frame = Frame(index: i, passive: passive, needsSubject: !hasSubject,
                             objects: max(0, slots), total: verb.objects)
        // A verbal predicate completes the nominal operator as a clause.
        // Its internal arguments are governed by the verb, never by إنّ/كان.
        clause.operatorIndex = nil
        clause.predicatePending = false
        clause.pendingCoordination = nil
        clause.frontedObject = nil
        clause.gap = nil
        clause.mood = nil
        lastNoun = nil

        if prohibited, t.manual == nil, verb.ending == .regular, !passive, next?.suffix == "ك" {
            let indicative = t.finite(verb, mood: .nominative, governor: nil, connected: false, preferActive: true).0
            if indicative.reading != decision.reading {
                decision.uncertain = true
                decision.alternatives.append(indicative.reading)
                decision.reason = "يرجّح ضمير المخاطب النهي والجزم، ويجوز الرفع إن أُريد الإخبار بالنفي."
                decision.reasonEN = "The second-person suffix favors a prohibition. A negative statement would take the indicative."
            }
        }
        if verb.inferred && !decision.uncertain {
            decision.uncertain = true
            decision.reason += " رُجّحت الفعلية من الضبط والسياق دون تعيين جذر معجمي."
            decision.reasonEN += " The written vowels and local syntax support a verb reading without establishing a root."
        }

        let singleArgument = !hasSubject && nextArgument != nil && after == nil && !explicitObject
            && verb.objects > 0 && t.suffix.isEmpty
        if let other = verb.passive, other != verb.form, !preferActive, singleArgument || decision.uncertain,
            t.source.matches(Spelling(other), at: t.start, ignoringLast: verb.tense == .present),
            t.source.matches(Spelling(verb.form), at: t.start, ignoringLast: verb.tense == .present)
        {
            let form = passive ? verb.form : other
            let alternative = Verb(form, verb.tense, verb.objects, subject: verb.subject, ending: verb.ending)
            let candidate = t.finite(alternative, mood: mood, governor: governor, connected: connected, preferActive: false).0
            if !candidate.uncertain && candidate.reading != decision.reading {
                decision.uncertain = true
                decision.alternatives.append(candidate.reading)
                decision.reason = "يحتمل الضبط البناء للمعلوم أو للمجهول، فيختلف دور الاسم التالي."
                decision.reasonEN = "Both voices fit the written marks. The following noun's role depends on the chosen voice."
            }
        }
        // Voice may still be ambiguous after لم or لن. Both complete
        // readings carry the same governed mood and liaison treatment.
        if verb.tense == .present, governor != nil, decision.state == mood.label.ar {
            decision.linkedReading = true
            if decision.uncertain && mood == .jussive && connected && t.manual == nil &&
                decision.sign.contains("السكون") {
                decision.reason += " الجزم باقٍ على الوجهين، والكسرة للوصل."
                decision.reasonEN += " Both voices remain jussive. The kasra is for liaison."
            }
        }
        if i > 0 && tokens[i - 1].key == "من" && !results[i - 1].alternatives.isEmpty,
            let nominal = nominalAfterMin(t, at: i), nominal != decision.reading
        {
            decision.uncertain = true
            decision.alternatives.append(nominal)
        }
        return decision
    }

    mutating func analyze(_ i: Int, _ t: Token, next: Token?, after: Token?) -> Decision {
        let key = t.key
        if clause.conditional?.linkedAnswer == i {
            clause = Clause()
            lastNoun = nil
        }
        if let prefixed = boundLam(i, t, next: next, after: after) { return prefixed }
        // Oath wāw and resumptive wāw share the same spelling. A following
        // affirmative reply or explicit genitive supplies the missing cue.
        let bare = t.source.bare
        let explicitTa = bare == "تالله" || bare == "وتالله"
        let response = next?.source.bare == "لقد" && next?.source.vowel(0) != kasra
            && after?.finiteCandidate?.tense == .past
        if explicitTa || (i == 0 && (bare == "والله" || bare == "بالله") &&
                            (response || (bare == "والله" && t.manual == kasra))) {
            let v = bare == "بالله" ? "بِ" : bare == "والله" ? "وَ" : bare == "تالله" ? "تَ" : "وَتَ"
            var s = Surface(t.source, t.base)
            s.apply(v + "اللَّهِ", at: 0)
            var d = Decision(s, ("اسم علم", "Proper noun"), genitiveRole, Case.genitive.label, signOf(kasra),
                ("جُرّ بحرف القسم المتّصل به، والجار والمجرور متعلّقان بفعل قسم محذوف.",
                 "An attached oath particle governs the genitive. Its verb of swearing is implicit."),
                carrier: bare.count - 1)
            d.cuts = v.count == 2 ? [1, 2] : [1]
            d.linkedReading = true
            d.illustrationIDs = ["12:91"]
            clause = Clause()
            clause.oath = s.conflict ? nil : i
            lastNoun = nil
            return d
        }
        if bare == "لقد", let next, next.finiteCandidate?.tense == .past, t.source.vowel(0) != kasra {
            let reply = clause.oath == i - 1
            let role: Label = reply ? ("لام جواب القسم وقد", "Oath response and qad")
                                    : ("لام التوكيد وقد", "Emphatic lām and qad")
            let reason: Label = reply
                ? ("اللام في جواب القسم، وقد للتحقيق مع الماضي.",
                   "The lām introduces the response to the oath. Qad reinforces the perfect verb.")
                : ("اللام للتوكيد وقد للتحقيق مع الماضي.",
                   "The lām adds emphasis. Qad reinforces the perfect verb.")
            var s = Surface(t.source, t.base)
            s.apply(next.beginsWithWasl ? "لَقَدِ" : "لَقَدْ", at: 0)
            var d = Decision(s, particlePOS, role, noRole, noSign, reason)
            d.cuts = [1]
            d.linkedReading = true
            if reply { d.illustrationIDs = ["12:91"] }
            clause.oath = nil
            return d
        }
        // The elided alif in بسم is a spelling convention. Preserve the
        // three written letters and distinguish it from the verb بَسَمَ.
        if let next, next.simpleWord, !next.conjunction, next.key == "الله",
           next.caseEvidence.admits(.genitive), ["بسم", "وبسم", "فبسم", "سبحان", "وسبحان", "فسبحان"].contains(t.source.bare) {
            let prefix = t.source.bare.first == "و" ? "وَ" : t.source.bare.first == "ف" ? "فَ" : ""
            let name = t.source.bare.hasSuffix("بسم")
            let role: Label = name ? genitiveRole : ("مفعول مطلق", "Cognate accusative")
            let reason: Label = name
                ? ("جُرّ الاسم بالباء وهو مضاف. حُذفت ألفه في رسم البسملة.",
                   "The prefixed bāʾ governs the construct head. Its alif is omitted in this spelling.")
                : ("مصدر منصوب بفعل محذوف تقديره أسبّح، وهو مضاف.",
                   "A verbal noun in the accusative governed by an understood verb of glorification. It heads a construct.")
            let state: Case = name ? .genitive : .accusative
            var surface = Surface(t.source, t.base)
            surface.apply(prefix + (name ? "بِسْمِ" : "سُبْحَانَ"), at: 0)
            var d = Decision(surface, nounPOS, role, state.label, signOf(state.vowel), reason, carrier: t.end)
            d.cuts = (prefix.isEmpty ? [] : [1]) + (name ? [prefix.count+1] : [])
            d.linkedReading = true
            d.illustrationIDs = [name ? "1:1" : "30:17"]
            assignments[i] = Assignment(role, state, nil, reason)
            clause.possessor = i
            lastNoun = i
            return d
        }
        if t.attachedPrep, t.suffix.isEmpty, let form = demonstratives[key] {
            let role: Label = ("اسم إشارة", "Demonstrative")
            let reason: Label = ("اسم الإشارة مبني في محل جر بالحرف المتّصل به. لا يدخله التنوين.",
                                 "The prefixed preposition governs an indeclinable demonstrative. It takes no nunation.")
            let assignment = Assignment(role, .genitive, nil, reason)
            assignments[i] = assignment
            lastNoun = i
            clause.prep = nil
            clause.possessor = nil
            if clause.topic == nil && clause.frame == nil { clause.fronted = i }
            var d = fixedWord(t, form, role, pos: role, state: localCase(.genitive), reason: reason)
            d.linkedReading = true
            return d
        }
        if t.simpleWord, let choices = homographs[key], tokens.count == 1 {
            let compatible = choices.filter { t.source.matches(Spelling($0), at: t.start) }
            if compatible.count != 1 { return ambiguous(t, choices: choices) }
        }
        if key == "أمس", t.simpleWord, clause.prep == nil, clause.possessor == nil,
           clause.frame != nil, i + 1 == tokens.count {
            return fixedWord(t, "أَمْسِ", ("ظرف زمان", "Adverb of time"), pos: nounPOS,
                             state: ("مبني في محل نصب", "Indeclinable in accusative position"),
                             reason: ("دلّ على اليوم السابق وهو مجرّد من أل والإضافة.",
                                      "Refers to yesterday without an article or possessive complement."),
                             governor: clause.frame?.index)
        }
        if let call = clause.vocative, t.simpleWord, ["أيها", "أيتها"].contains(key),
           next?.article == true, next?.conjunction == false, next?.attachedPrep == false {
            clause.vocative = nil
            let feminine = key == "أيتها"
            var d = fixedWord(t, feminine ? "أَيَّتُهَا" : "أَيُّهَا", ("منادى", "Vocative"),
                              pos: nounPOS, state: localCase(.accusative),
                              reason: ("المنادى مبني على الضم في محل نصب، وها للتنبيه.",
                                       "The vocative takes a fixed damma in accusative position. Hā draws attention."),
                              governor: call)
            d.sign = "الضم"
            d.signEN = "Damma"
            d.carrier = feminine ? 2 : 1
            d.cuts = [key.count-2]
            d.linkedReading = true
            lastNoun = i
            return d
        }
        if t.conjunction { clause.pendingCoordination = lastNoun }
        if !t.article && t.suffix.isEmpty && (key == "من" || key == "ما"),
           let reading = manOrMa(i, t, next: next) { return reading }
        if t.independent || (t.attachedPrep && !t.article && key == "أن") {
            // A preposition or a construct head governs the entire verbal
            // noun introduced by أنْ/أنّ, not the next noun inside the clause.
            if key == "أن" {
                clause.prep = nil
                clause.possessor = nil
                clause.pendingCoordination = nil
            }
            if let conjunction = conjunctions[key] {
                clause.pendingCoordination = lastNoun
                if next?.finiteCandidate != nil || next.flatMap({ copulas[$0.key] ?? accusatives[$0.key] }) != nil {
                    clause = Clause()
                    lastNoun = nil
                }
                return fixedWord(t, conjunction, ("حرف عطف", "Coordinating conjunction"))
            }
            let light = t.suffix.isEmpty && !t.source.marks[t.end].contains(shadda)
                && (t.manual == nil || t.manual == sukun)
            if key == "إن" && light {
                if containsRestriction(after: i) {
                    clause.negated = true
                    return fixedWord(t, "إِنْ", negativeRole, reason: (
                        "جاءت «إنْ» للنفي مع «إلا» للحصر.", "In this restrictive construction, in negates what precedes illā."))
                }
                if let span = condition(at: i, explicit: t.manual == sukun) {
                    clause = Clause()
                    lastNoun = nil
                    clause.conditional = span
                    var d = fixedWord(t, "إِنْ", ("حرف شرط جازم", "Conditional particle"),
                                      reason: ("يربط الشرط بجوابه.", "It links condition and consequence."))
                    if !span.hasAnswer { d.uncertain = true }
                    return d
                }
                if t.manual == sukun { return ambiguous(t, choices: ["إِنْ"]) }
            }
            if key == "لكن" && light && (t.manual == sukun || next?.finiteCandidate != nil) {
                clause = Clause()
                lastNoun = nil
                return fixedWord(t, "لَكِنْ", ("حرف استدراك", "Adversative particle"),
                                 reason: ("لا تعمل «لكنْ» المخففة عمل «لكنّ».",
                                          "Ungeminated lākin introduces a contrast without assigning case."))
            }
            if ["علي", "إلي", "لدي"].contains(key) && !t.suffix.isEmpty {
                let form = key == "علي" ? "عَلَيْ" : key == "إلي" ? "إِلَيْ" : "لَدَيْ"
                return fixedWord(
                    t, form, key == "لدي" ? ("ظرف", "Adverbial") : ("حرف جر", "Preposition"),
                    pos: key == "لدي" ? nounPOS : particlePOS,
                    reason: ("وقع الضمير المتصل في محل جر.", "The attached pronoun is in genitive position."))
            }
            if let form = prepositions[key], key != "حتى" || next?.finiteCandidate == nil {
                clause.pendingCoordination = nil
                if t.suffix.isEmpty { clause.prep = i }
                if clause.frame == nil && clause.topic == nil && clause.operatorIndex == nil { clause.fronted = i }
                let links = key == "من" && t.suffix.isEmpty && t.manual != sukun && next?.beginsWithWasl == true
                    && next?.attachedPrep == false && next?.conjunction == false
                var d = fixedWord(
                    t, links ? "مِنَ" : form, ("حرف جر", "Preposition"),
                    reason: ("يجر الاسم الذي يليه أو الضمير المتصل به.", "It governs the following noun or attached pronoun."))
                if key == "من", t.suffix.isEmpty, t.source.vowel(t.start) == nil, t.manual == nil,
                    let next, next.article, next.caseEvidence == .none, !next.attachedPrep, !next.conjunction,
                    clause.frame == nil && clause.topic == nil
                {
                    d.uncertain = true
                    d.alternatives = [fixedWord(t, "مَنِ", questionRole, pos: nounPOS).reading]
                }
                return d
            }
            let interveningLa = key == "أن" && next?.simpleWord == true && next?.key == "لا" && next?.conjunction == false
            let following = interveningLa ? after : next
            let lightAn = key == "أن" && light && (t.manual == sukun || following?.finiteCandidate != nil)
            if lightAn && following?.finiteCandidate?.tense != .present {
                var d = fixedWord(t, "أَنْ", ("حرف مصدري", "Infinitival particle"),
                                  reason: ("تُؤوّل مع صلتها بمصدر، ولا تنصب الماضي.",
                                           "It forms a verbal noun with its clause. A perfect verb takes no subjunctive mood."))
                if following?.finiteCandidate?.tense != .past { d.uncertain = true }
                return d
            }
            if key == "حتى", next?.finiteCandidate?.tense == .past {
                return fixedWord(t, "حَتَّى", ("حرف ابتداء", "Clause introducer"),
                                 reason: ("تبدأ جملة فعلها ماضٍ.", "It introduces a clause with a perfect verb."))
            }
            if lightAn || key == "حتى" || subjunctives[key] != nil && key != "أن" {
                let licensed = following?.finiteCandidate?.tense == .present && following?.conjunction == false
                if licensed { clause.mood = Mood(state: .accusative, particle: i, target: i + (interveningLa ? 2 : 1)) }
                var d = fixedWord(t, subjunctives[key] ?? "حَتَّى", ("حرف نصب", "Subjunctive particle"))
                if !licensed { d.uncertain = true }
                return d
            }
            if key == "لما", next?.finiteCandidate?.tense == .past {
                return fixedWord(t, "لَمَّا", ("ظرف زمان", "Temporal adverb"), pos: nounPOS, state: fixed,
                                 reason: ("تدل على وقت وقوع الحدث الماضي.", "It locates the past event in time."))
            }
            let indirectAddress = next?.key.first == "ت" && next?.manual == nil && clause.topic == nil
                && clause.operatorIndex == nil && after?.suffix == "ك" && after?.attachedPrep == false
                && after?.caseEvidence.admits(.accusative) == true
            let prohibition =
                key == "لا" && next?.finiteCandidate?.tense == .present && clause.mood?.target != i + 1
                && clause.conditional?.protasis != i + 1
                && (indirectAddress || next?.manual == sukun || next?.verb?.ending == .shortened || next?.verb?.ending == .deleted)
            if let form = prohibition ? "لَا" : jussives[key] {
                let licensed = next?.finiteCandidate?.tense == .present && next?.conjunction == false
                if licensed { clause.mood = Mood(state: .jussive, particle: i, target: i + 1) }
                clause.negated = true
                var d = fixedWord(
                    t, form, prohibition ? ("لا الناهية", "Prohibitive particle") : ("حرف نفي وجزم", "Negative jussive particle"))
                if !licensed { d.uncertain = true }
                return d
            }
            if let form = accusatives[key] ?? copulas[key] {
                clause = Clause()
                lastNoun = nil
                clause.operatorIndex = i
                clause.particle = key
                clause.predicatePending = !t.suffix.isEmpty
                if !t.suffix.isEmpty { clause.topic = i }
                let copula = copulas[key] != nil
                let role: Label = copula ? ("فعل ناسخ", "Copular verb") : ("حرف ناسخ", "Accusative particle")
                return fixedWord(
                    t, form, role, pos: copula ? ("فعل ماض", "Perfect verb") : particlePOS,
                    state: copula ? fixed : noRole,
                    reason: copula
                        ? ("يرفع اسمه وينصب خبره.", "Its subject is nominative and predicate accusative.")
                        : ("ينصب اسمه ويرفع خبره.", "Its subject is accusative and predicate nominative."))
            }
            if let form = relatives[key] {
                return relative(i, t, form: form, free: false)
            }
            if let form = demonstratives[key] ?? pronouns[key] {
                let pos: Label =
                    demonstratives[key] != nil ? ("اسم إشارة", "Demonstrative") : ("ضمير منفصل", "Independent pronoun")
                let assignment = assign(i, t, construct: false, next: next)
                assignments[i] = assignment
                lastNoun = i
                return fixedWord(
                    t, form, assignment.role, pos: pos, state: localCase(assignment.state),
                    reason: assignment.reason, governor: assignment.governor)
            }
            if let form = questions[key] {
                return fixedWord(
                    t, form, key == "هل" ? ("حرف استفهام", "Question particle") : questionRole,
                    pos: key == "هل" ? particlePOS : nounPOS, state: key == "هل" ? noRole : fixed)
            }
            if let form = particles[key] {
                var role: Label = ("حرف", "Particle")
                switch key {
                case "يا": clause.vocative = i; role = ("حرف نداء", "Vocative particle")
                case "إلا": clause.exception = i; role = ("أداة استثناء", "Exception particle")
                case "لا":
                    clause.negated = true
                    if let next, !next.definite, next.finiteCandidate == nil && next.nominal && !next.tanwin {
                        clause.existential = i
                        role = ("لا النافية للجنس", "Categorical negation")
                    } else {
                        role = negativeRole
                    }
                case "قد": role = ("حرف تحقيق أو تقليل", "Aspect particle")
                case "سوف": role = ("حرف استقبال", "Future particle")
                case "إذا", "لو": role = ("أداة شرط غير جازمة", "Non-jussive conditional")
                default: break
                }
                return fixedWord(t, form, role)
            }
        }
        if let parent = parents.last, let frame = clause.frame, !frame.needsSubject && frame.objects == 0,
            !t.conjunction && !t.attachedPrep,
            (t.adjective && !t.definite) || (t.finiteCandidate != nil && parent.clause.topic != nil)
        {
            clause = parent.clause
            lastNoun = parent.head
            parents.removeLast()
        }
        if let verb = t.verb, isVerb(t, at: i) {
            return predicate(i, t, verb: verb, next: next, after: after)
        }
        if !t.nominal && !t.tanwin && t.manual == nil && !t.isBrokenDiptote && !adverbs.contains(key) {
            // A word we cannot classify is an attachment barrier. Do not
            // silently promote a later noun to subject or object across it.
            clause = Clause()
            parents.removeAll(keepingCapacity: true)
            lastNoun = nil
            return Decision(t.surface, unknown, unknown, unknown, unknown, review, uncertain: true)
        }
        let construct = constructHead(t, next: next, after: after)
        let a = assign(i, t, construct: construct, next: next)
        if a.role.ar == unknown.ar {
            // No argument position is available. Do not turn a placeholder
            // case into a visible ending or a head for later coordination.
            lastNoun = nil
            return Decision(t.surface, nounPOS, unknown, unknown, unknown, review, uncertain: true)
        }
        if construct { clause.possessor = i }
        assignments[i] = a
        lastNoun = i
        var reading = t.noun(a, construct: construct)
        if t.source.bare == "والله", tokens.count == 1, t.manual == nil {
            reading.uncertain = true
            reading.alternatives.append("وَاللَّهِ")
            reading.reason = "يحتمل أن تكون الواو للاستئناف فيُرفع الاسم، أو للقسم فيُجرّ. يُعيّن السياق المراد."
            reading.reasonEN = "The wāw can introduce a statement with a nominative topic, or an oath with a genitive noun. Check the continuation."
        }
        if t.contractedName, i > 0, tokens[i-1].article, tokens[i-1].key == "حمد" {
            reading.illustrationIDs = ["1:2"]
        }
        if ["منادى", "تابع المنادى", "توكيد معنوي", "ظرف زمان", "مستثنى"].contains(reading.role)
            || (reading.role == "بدل" && i > 0 && tokens[i-1].key == "إلا")
            || (construct && ["كل", "غير"].contains(t.key)) || (construct && next?.key == "الله")
            || (a.role.ar == constructRole.ar && a.governor.map { ["كل", "غير"].contains(tokens[$0].key) } == true)
            || a.governor.map({ results.indices.contains($0) && results[$0].pos == "فعل مضارع ناسخ" }) == true {
            reading.linkedReading = true
        }
        // While a productive construct head is still being entered, committing
        // nunation would preclude a later complement. Offer both readings now.
        if pending && next == nil && t.manual == nil && t.canPossess &&
            ["كتاب", "قلم", "دفتر", "صاحب", "أستاذ", "معلم", "اسم", "باب", "بيت", "مدير",
             "رئيس", "طالب", "ابن", "بنت", "غرفة", "مكتب", "بعض", "كل", "موضوع", "عنوان"].contains(t.key) {
            var open = t.noun(a, construct: true)
            if open.reading != reading.reading {
                open.uncertain = true
                open.alternatives = [reading.reading] + reading.alternatives
                return open
            }
        }
        return reading
    }

    func emphasisAgrees(_ word: Token, with head: Token) -> Bool {
        let selfWord = word.key == "نفس" || word.key == "عين"
        let many = word.key == "أنفس" || word.key == "أعين"
        if head.number == .dual { return !selfWord && word.suffix == "هما" }
        if head.number == .masculine || humanPlurals.contains(head.key) {
            return !selfWord && word.suffix == "هم"
        }
        if head.number == .feminine && humanFeminineStems.contains(head.stem) {
            return !selfWord && word.suffix == "هن"
        }
        let feminine = head.key.hasSuffix("ة") || feminineNouns.contains(head.key) || nonHumanPlurals.contains(head.key)
        return !many && word.suffix == (feminine ? "ها" : "ه")
    }

    mutating func assign(_ i: Int, _ t: Token, construct: Bool, next: Token?) -> Assignment {
        if t.attachedPrep {
            clause.pendingCoordination = nil
            if clause.frame == nil && clause.topic == nil && clause.operatorIndex == nil && i == 0 {
                clause.fronted = i
            }
            if t.contractedName, !t.conjunction, let topic = clause.topic, topic == i-1,
               tokens[topic].article, tokens[topic].key == "حمد" {
                return Assignment(genitiveRole, .genitive, nil,
                    ("جرّته اللام، والجار والمجرور متعلّقان بخبر محذوف للمبتدأ.",
                     "Lām governs the genitive. The prepositional phrase attaches to an understood predicate."))
            }
            return Assignment(
                genitiveRole, .genitive, nil, ("جرّه حرف الجر المتصل به.", "The prefixed preposition governs this noun."))
        }
        if let prep = clause.prep {
            clause.prep = nil
            let open = tokens[prep].key == "من" && !results[prep].alternatives.isEmpty
            return Assignment(genitiveRole, .genitive, prep, prepReason, alternative: open ? .nominative : nil)
        }
        if let host = clause.possessor {
            clause.possessor = nil
            return Assignment(constructRole, .genitive, host, possessionReason)
        }
        if let vocative = clause.vocative {
            clause.vocative = nil
            let local = !construct && !t.support && !t.tanwin
            return Assignment(
                ("منادى", "Vocative"), .accusative, vocative,
                local
                    ? ("بني المنادى المفرد المقصود على ما يرفع به.", "A specific simple vocative takes its nominative form.")
                    : ("نُصب المنادى المضاف أو غير المقصود.", "A construct or non-specific vocative is accusative."),
                uncertain: local && !t.proper, local: local)
        }
        if let head = lastNoun, head == i-1, t.article, !t.conjunction,
           ["أيها", "أيتها"].contains(tokens[head].key), results[head].role == "منادى" {
            return Assignment(("تابع المنادى", "Dependent of the vocative"), .nominative, head,
                              ("يرفع الاسم المعرّف بأل بعد أيها وأيتها في النداء على قول الجمهور.",
                               "The definite noun after the vocative takes the nominative in the majority analysis."))
        }
        if let negative = clause.existential {
            clause.existential = nil
            clause.operatorIndex = negative
            clause.particle = "لا"
            clause.predicatePending = true
            return Assignment(
                ("اسم لا", "Subject of categorical negation"), .accusative, negative,
                (
                    "تنفي لا الجنس كله، ويُبنى اسمها المفرد على ما ينصب به.",
                    "Categorical negation gives its simple noun the form of the accusative."
                ), local: !construct)
        }
        if let exception = clause.exception {
            clause.exception = nil
            // In a negative restriction the constituent after إلا may
            // complete an open subject, object or predicate position.
            let openArgument = clause.frame.map { $0.needsSubject || $0.objects > 0 } ?? false
            let openPredicate = clause.predicatePending || (clause.frame == nil && clause.topic == lastNoun)
            if clause.negated, !openArgument, !openPredicate, let head = lastNoun,
               let prior = assignments[head], t.caseEvidence.admits(prior.state),
               (t.caseEvidence != .none || !t.caseEvidence.admits(.accusative)
                    || ["أحد", "القوم", "قوم", "طلاب", "رجال", "مسافرون"].contains(tokens[head].key)),
               prior.state != .accusative {
                return Assignment(("بدل", "Apposition"), prior.state, head,
                    ("بعد النفي في الاستثناء التام المتصل يجوز الإتباع ويجوز النصب على الاستثناء.",
                     "In a complete negative exception the noun may follow its antecedent in case or take the accusative."),
                    uncertain: t.caseEvidence == .none,
                    alternative: t.caseEvidence.admits(.accusative) ? .accusative : nil)
            }
            if !clause.negated || (lastNoun != nil && !openArgument && !openPredicate) {
                return Assignment(
                    ("مستثنى", "Exception"), .accusative, exception,
                    ("نُصب المستثنى بعد إلا في الاستثناء التام.", "The exception follows a complete construction with illā."),
                    uncertain: clause.negated)
            }
        }
        if let head = clause.pendingCoordination, let a = assignments[head] {
            clause.pendingCoordination = nil
            if t.definite && t.caseEvidence == .nominative && a.state != .nominative,
                let next, !next.conjunction && (next.finiteCandidate != nil || (next.adjective && !next.definite))
            {
                clause = Clause()
                clause.topic = i
                return Assignment(topicRole, .nominative, nil, (
                    "تبدأ بعد الواو جملة اسمية جديدة لها خبرها.",
                    "A new nominal clause with its own predicate follows the conjunction."))
            }
            return Assignment(
                ("معطوف", "Coordinated noun"), a.state, head,
                ("يتبع المعطوفُ المعطوفَ عليه في الإعراب.", "It shares the case of the coordinated noun."),
                uncertain: a.uncertain, alternative: a.alternative)
        }
        if let head = lastNoun, head == i - 1, let a = assignments[head] {
            let prior = tokens[head]
            if !t.conjunction, construct, t.key == "غير", !clause.negated,
               let frame = clause.frame, !frame.needsSubject, frame.objects == 0,
               prior.number == .masculine || prior.number == .feminine
                || humanPlurals.contains(prior.key) || prior.key == "قوم" {
                return Assignment(("مستثنى", "Exception"), .accusative, frame.index,
                    ("نُصبت غير على الاستثناء في الكلام التام المثبت، وما بعدها مضاف إليه.",
                     "In a complete affirmative exception ghayr takes the accusative and governs a genitive."))
            }
            if !t.conjunction && prior.definite && !t.suffix.isEmpty && !t.article,
               ["نفس", "عين", "أنفس", "أعين", "كل", "جميع"].contains(t.key),
               t.caseEvidence.admits(a.state), emphasisAgrees(t, with: prior) {
                return Assignment(("توكيد معنوي", "Emphatic dependent"), a.state, head,
                    ("اتصل بلفظ التوكيد ضمير يعود على المؤكَّد، فتبعه في الإعراب.",
                     "The attached pronoun refers back to the preceding noun. The emphatic expression follows its case."))
            }
            if demonstratives[prior.key] != nil && t.article {
                return Assignment(
                    ("بدل", "Apposition"), a.state, head,
                    ("يوضح المشار إليه ويتبعه في الإعراب.", "It identifies the demonstrative and shares its case."))
            }
            if t.proper && prior.article && !t.adjective && (clause.frame?.objects ?? 0) == 0 {
                return Assignment(
                    ("بدل", "Apposition"), a.state, head,
                    ("يبيّن الاسم السابق ويتبعه في الإعراب.", "The name identifies the preceding noun and shares its case."),
                    uncertain: true)
            }
            if t.adjective && t.article == prior.definite && (!clause.predicatePending || t.article)
                && (!prior.proper || a.role.ar == constructRole.ar)
            {
                return modifier(t, head: head, prior: a)
            }
        }
        if i > 0 && (quantities.contains(tokens[i - 1].key) || ["ازداد", "امتلأ"].contains(tokens[i - 1].key))
            && !t.definite
        {
            return Assignment(
                ("تمييز", "Specification"), .accusative, i - 1,
                ("يفسر إبهام المقدار أو النسبة.", "It specifies a quantity or clarifies a degree."))
        }
        if clause.frame == nil, clause.topic == nil, clause.operatorIndex == nil,
           !t.conjunction, !t.definite, t.caseEvidence.admits(.accusative), construct,
           (t.key == "كل" || t.key == "بعض"), let following = next, times.contains(following.key),
           tokenAt(i+2)?.finiteCandidate != nil, tokenAt(i+2)?.conjunction == false {
            return Assignment(("ظرف زمان", "Adverb of time"), .accusative, i+2,
                ("تقدّم ظرف الزمان على الفعل الذي يبيّن وقت وقوعه.",
                 "This time expression precedes the event that it locates."))
        }
        if let frame = clause.frame, !t.conjunction, !t.definite,
           (t.key == "كل" || t.key == "بعض") && construct && next.map({ times.contains($0.key) }) == true
            || times.contains(t.stem) && (t.support || t.manual == fathatan || construct
                || (t.key == "مساء" && !frame.needsSubject && frame.objects == 0)) {
            return Assignment(("ظرف زمان", "Adverb of time"), .accusative, frame.index,
                ("يبيّن وقت وقوع الفعل أو تكراره، ويُضاف لفظ الشمول إلى اسم الزمان.",
                 "It specifies when or how often the event occurs. A quantifier can head the time expression."))
        }
        if adverbs.contains(t.key) {
            return Assignment(
                ("ظرف", "Adverbial"), .accusative, clause.frame?.index,
                ("يدل على زمان الحدث أو مكانه.", "It situates the event in time or place."))
        }
        if let op = clause.operatorIndex {
            let copula = copulas[clause.particle] != nil
            let name = clause.particle
            if !clause.predicatePending {
                clause.predicatePending = true
                clause.topic = i
                return Assignment(
                    ("اسم " + name, copula ? "Subject of the copular verb" : "Subject of the accusative particle"),
                    copula ? .nominative : .accusative, op,
                    copula
                        ? ("يرفع الفعل الناسخ اسمه.", "The copular verb takes a nominative subject.")
                        : ("ينصب الحرف الناسخ اسمه.", "The particle takes an accusative subject."))
            }
            clause.operatorIndex = nil
            clause.predicatePending = false
            return Assignment(
                ("خبر " + name, copula ? "Copular predicate" : "Predicate of the particle"),
                copula ? .accusative : .nominative, op,
                copula
                    ? ("ينصب الفعل الناسخ خبره.", "The copular predicate is accusative.")
                    : ("يرفع الحرف الناسخ خبره.", "The predicate of this particle is nominative."))
        }
        if var frame = clause.frame {
            let orderOpen = frame.needsSubject && !frame.passive && frame.objects > 0
            let nextArgument = !construct && next?.conjunction == false && next?.attachedPrep == false
                && next?.adjective == false && next?.finiteCandidate == nil
                && (next?.nominal == true || next?.tanwin == true || next?.manual != nil)
            let delayed = orderOpen && (t.caseEvidence == .accusative || t.caseEvidence == .oblique
                || (nextArgument && next?.caseEvidence == .nominative && t.caseEvidence == .none))
            if frame.needsSubject && !delayed {
                frame.needsSubject = false
                let ambiguous = orderOpen && t.caseEvidence == .none && !construct && t.definite
                    && (next == nil || (nextArgument && next?.caseEvidence == CaseEvidence.none && next?.definite == true))
                frame.alternateObject = ambiguous && nextArgument
                clause.frame = frame
                if frame.passive {
                    return Assignment(deputyRole, .nominative, frame.index, deputyReason,
                                      uncertain: results[frame.index].uncertain)
                }
                let reason: Label = ambiguous
                    ? ("رُجِّح الفاعل لتقدّمه، ويحتمل النصب على المفعولية لغياب علامة فاصلة.",
                       "Word order favors a subject, but the unmarked noun can also be an object.")
                    : ("أُسند إليه الفعل المبني للمعلوم.", "The active verb is predicated of this subject.")
                return Assignment(
                    subjectRole, .nominative, frame.index, reason,
                    uncertain: orderOpen && next == nil && t.caseEvidence == .none,
                    alternative: ambiguous ? .accusative : nil)
            }
            if frame.objects > 0 {
                let role: Label =
                    frame.total < 2
                    ? objectRole
                    : frame.objects == 2 ? ("مفعول به أول", "First object") : ("مفعول به ثان", "Second object")
                frame.objects -= 1
                let ambiguous = frame.alternateObject
                frame.alternateObject = false
                clause.frame = frame
                let reason: Label = ambiguous
                    ? ("رُجّح المفعول به لتأخّره، ويجوز أن يكون فاعلًا مؤخرًا.",
                       "Word order favors an object, but a delayed subject is also possible.")
                    : objectReason
                return Assignment(role, .accusative, frame.index, reason, alternative: ambiguous ? .nominative : nil)
            }
            if ["ازداد", "امتلأ", "زاد", "زادت"].contains(tokens[frame.index].key) {
                return Assignment(
                    ("تمييز", "Specification"), .accusative, frame.index,
                    ("يوضح النسبة المبهمة.", "It specifies the respect in which the change occurred."))
            }
            if (t.adjective || t.support) && !t.definite {
                return Assignment(
                    ("حال", "Circumstantial qualifier"), .accusative, frame.index,
                    ("يبيّن هيئة صاحبه وقت وقوع الفعل.", "It describes a participant at the time of the action."))
            }
            return Assignment(unknown, .nominative, nil, review, uncertain: true)
        }
        if let topic = clause.topic {
            return Assignment(
                predicateRole, .nominative, topic,
                ("أتمّ معنى المبتدأ.", "It completes the statement about the topic."))
        }
        if let next, !next.conjunction, let verb = next.finiteCandidate, verb.objects > 0,
            !verb.voice(next).passive, next.suffix.isEmpty,
            t.caseEvidence == .accusative || t.caseEvidence == .oblique
        {
            clause.frontedObject = i + 1
            return Assignment(("مفعول به مقدم", "Fronted direct object"), .accusative, i + 1, objectReason)
        }
        clause.topic = i
        if let front = clause.fronted {
            if results[front].role == questionRole.ar {
                return Assignment(
                    ("مبتدأ مؤخر", "Delayed topic"), .nominative, front,
                    ("تقدّم اسم الاستفهام خبرًا عن المبتدأ.", "The interrogative predicate precedes its topic."))
            }
            return Assignment(
                ("مبتدأ مؤخر", "Delayed topic"), .nominative, front,
                ("تقدّم الخبر شبه الجملة على المبتدأ.", "A prepositional predicate precedes its topic."))
        }
        return Assignment(topicRole, .nominative, nil, topicReason, uncertain: next == nil)
    }
}


extension ArabicGrammar {
    static func knownDiptote(_ key: String) -> Bool { diptotes.contains(key) }
    static func brokenPluralOrSingular(_ key: String) -> Bool { brokenAT.contains(key) }

    static func hasBoundPronoun(_ text: String) -> Bool {
        !Token(text, baseline: text).suffix.isEmpty
    }

    /// Reuse the host's morphology for nouns licensed by a larger construction.
    /// Neither the last glyph nor a suffix such as ين decides role or case.
    static func exclamatorySubject(_ raw: String, prior: Decision) -> Decision? {
        let t = Token(raw, baseline: prior.reading)
        guard t.source.valid, t.end < 128, t.attachedPrep, !t.conjunction,
              t.source.bare.first == "ب", t.definite, t.caseEvidence.admits(.genitive),
              t.article || t.proper || !t.suffix.isEmpty else { return nil }
        var d = t.noun(Assignment(subjectRole, .genitive, 0,
            ("الباء زائدة في صيغة التعجّب. مجرورها فاعل في المعنى ومحلّه الرفع.",
             "The exclamatory bāʾ marks a surface genitive. The noun is the subject in nominative position.")),
             construct: false)
        guard d.state != unknown.ar && d.reason != spellingWarning.ar else { return nil }
        d.state = "مجرور لفظًا مرفوع محلًّا"
        d.stateEN = "Genitive in form, nominative in position"
        d.cuts = prior.cuts
        d.linkedReading = true
        return d
    }

    static func complement(_ raw: String, prior: Decision, state: ArabicCase,
                           role: (String, String), governor: Int?, reason: (String, String),
                           definite: Bool, lexical: String? = nil) -> Decision? {
        let word = Token(raw, baseline: lexical ?? prior.reading)
        guard word.source.valid, word.end < 128, !word.attachedPrep, !word.conjunction,
              word.nominal, word.caseEvidence.admits(state),
              word.definite == definite || (word.support && properNames.contains(word.stem) && definite),
              !word.article || !word.tanwin,
              word.article || word.proper || word.support || !word.suffix.isEmpty || knownNoun(word.stem),
              state != .jussive else { return nil }
        var result = word.noun(Assignment(role, state, governor, reason), construct: false)
        guard result.reason != spellingWarning.ar else { return nil }
        if result.state == unknown.ar {
            // A supplied short case vowel on a triptote proper noun without
            // nunation identifies the role but warrants spelling review.
            guard word.proper, word.manual == state.vowel, word.suffix.isEmpty,
                  let form = nominalForms[word.key],
                  word.source.matches(Spelling(form), at: word.start, ignoringLast: true) else { return nil }
            result.state = state.label.ar
            result.stateEN = state.label.en
            result.sign = signOf(state.vowel).ar
            result.signEN = signOf(state.vowel).en
            result.reason = "توافق الحركة هذا الوجه، وحُفظ ما كُتب. راجع تنوين العَلَم المصروف."
            result.reasonEN = "The vowel fits this reading. Check whether the name needs nunation."
        }
        result.cuts = prior.cuts
        result.linkedReading = true
        return result
    }
}

// Only recognize a complete, bounded construction. Do not infer a negative
// predicate from the opening of a longer relative or interrogative clause.
extension ArabicGrammar {
    private static func fixedMember(
        _ raw: String, _ reading: String, _ pos: Label, _ role: Label, _ state: Label, _ reason: Label,
        governor: Int? = nil, uncertain: Bool = false
    ) -> Decision? {
        guard let form = ArabicMarks.merge(raw, reading, carrier: nil) else { return nil }
        var d = Decision(Surface(Spelling(form.full), Spelling(form.full)),
                         pos, role, state, noSign, reason, governor: governor, uncertain: uncertain)
        d.linkedReading = true
        return d
    }

    static func negativePredicate(_ words: [String], prior: [Decision]) -> [Decision]? {
        let restricted = words.count == 4 && Spelling(words[2]).bare == "إلا"
        guard words.count == 3 || restricted else { return nil }
        let last = words.count - 1
        let subject = Token(words[1], baseline: prior[1].reading)
        var predicate = Token(words[last], baseline: prior[last].reading)
        let reinforced = predicate.attachedPrep && words[last].first?.unicodeScalars.first == "ب"
        let invariant = subject.key == "أنت" && subject.manual == kasra
            ? "أَنْتِ" : demonstratives[subject.key] ?? pronouns[subject.key]
        let feminineDual = predicate.number == .dual && predicate.stem.hasSuffix("ت")
            && adjectives[String(predicate.stem.dropLast())] != nil
        guard subject.source.valid, predicate.source.valid, subject.end < 128, predicate.end < 128,
              subject.definite, !subject.attachedPrep, !subject.conjunction,
              !predicate.conjunction, !predicate.definite, !predicate.attachedPrep || reinforced,
              !reinforced || (!restricted && predicate.adjective),
              predicate.adjective || knownNoun(predicate.stem) || predicate.number == .feminine || feminineDual,
              predicate.verb == nil, predicate.suffix.isEmpty else { return nil }
        // The same ين spelling may have -ayni or -īna. A dual subject
        // and a corresponding adjective supply number independently of case.
        if predicate.adjective || feminineDual {
            if subject.number == .dual && predicate.key.hasSuffix("ين") {
                predicate.number = .dual
            } else if subject.number == .masculine && predicate.key.hasSuffix("ين") && !feminineDual {
                predicate.number = .masculine
            }
        }

        // Both constructions are possible when the predicate has the same
        // letters in the two cases. Rank only readings the writer could have
        // written, including the supporting alif of accusative tanwīn.
        func interpretation(_ governing: Bool) -> [Decision]? {
            guard !restricted || !governing else { return nil }
            let negative = governing
                ? ("ما الحجازية", "Governing negative mā")
                : ("ما النافية", "Non-governing negative mā")
            let reason: Label = restricted
                ? ("انتقض النفي بإلّا فبطل عمل ما وبقي المبتدأ والخبر مرفوعين.",
                   "The restriction with illā prevents mā from governing the predicate.")
                : governing ? ("تعمل ما في هذه القراءة عمل ليس، فترفع الاسم وتنصب الخبر.",
                               "In this reading mā works like laysa, with a nominative subject and an accusative predicate.")
                : ("على لغة تميم لا تغيّر ما إعراب الجملة الاسمية.",
                   "In the Tamīmī reading mā leaves the nominal sentence unchanged.")
            guard let ma = fixedMember(words[0], "مَا", particlePOS, negative, noRole, reason) else { return nil }
            let role = governing ? ("اسم ما", "Subject of mā") : topicRole
            let topic: Decision?
            if let form = invariant {
                topic = fixedMember(words[1], form, nounPOS, role, ("في محل رفع", "In nominative position"),
                                    reason, governor: governing ? 0 : nil)
            } else {
                topic = complement(words[1], prior: prior[1], state: .nominative, role: role,
                                   governor: governing ? 0 : nil, reason: reason, definite: true)
            }
            guard let topic else { return nil }
            var result = [ma, topic]
            if restricted {
                guard let limit = fixedMember(words[2], "إِلَّا", particlePOS, ("أداة حصر", "Restrictive particle"),
                                              noRole, reason) else { return nil }
                result.append(limit)
            }
            let predicateRole = governing ? ("خبر ما", "Predicate of mā") : ("خبر", "Predicate")
            if reinforced {
                guard predicate.caseEvidence.admits(.genitive) else { return nil }
                var d = predicate.noun(Assignment(predicateRole, .genitive, governing ? 0 : 1, reason),
                                       construct: false)
                guard d.state == "مجرور", d.reason != spellingWarning.ar else { return nil }
                d.cuts = [1]
                d.state = governing ? "مجرور لفظًا منصوب محلًّا" : "مجرور لفظًا مرفوع محلًّا"
                d.stateEN = governing ? "Genitive in form, accusative in position" : "Genitive in form, nominative in position"
                d.reason = "الباء لتوكيد النفي فجرّت الخبر لفظًا. محلّه النصب مع إعمال ما، والرفع مع إهمالها."
                d.reasonEN = "The reinforcing bāʾ gives the predicate a genitive form. Its position is accusative if mā governs, nominative otherwise."
                d.linkedReading = true
                result.append(d)
            } else {
                let state: Case = governing ? .accusative : .nominative
                guard predicate.caseEvidence.admits(state) else { return nil }
                let human = predicate.stem == "بشر" && invariant != nil && predicate.source.vowel(0) != kasra
                var d = predicate.noun(Assignment(predicateRole, state, governing ? 0 : 1, reason),
                                       construct: false, lexicalForm: human ? "بَشَر" : nil)
                guard d.state != unknown.ar, d.reason != spellingWarning.ar else { return nil }
                d.cuts = prior[last].cuts
                d.linkedReading = true
                result.append(d)
            }
            return result
        }
        let hijazi = interpretation(true), tamimi = interpretation(false)
        guard var result = hijazi ?? tamimi else {
            // A dual/plural mismatch cannot be repaired by taking the
            // pre-yāʾ vowel from one reading and sukūn from the other.
            guard (subject.number == .dual || subject.number == .masculine),
                  predicate.adjective || feminineDual, predicate.key.hasSuffix("ين") else { return nil }
            return words.map { word in
                var d = Decision(Surface(Spelling(word), Spelling(word)), nounPOS, unknown, unknown, unknown,
                    ("لا يوافق ضبط الخبر عدد الاسم في القراءة المدعومة. حُفظ النص للمراجعة.",
                     "The predicate marking does not agree in number with the subject in the supported reading. Review the original."),
                    uncertain: true)
                d.linkedReading = true
                return d
            }
        }
        if hijazi != nil, let alternative = tamimi {
            for index in result.indices {
                result[index].uncertain = true
                if result[index].reading != alternative[index].reading {
                    result[index].alternatives.append(alternative[index].reading)
                }
            }
        }
        return result
    }
}

// A suffix on the visible verb can already occupy its object slot.
// A fronted accusative then has an implicit governor, never a fabricated offset.
extension ArabicGrammar {
    static func resumedObject(_ words: [String], prior: [Decision]) -> [Decision]? {
        guard words.count == 2 else { return nil }
        let head = Token(words[0], baseline: prior[0].reading)
        let tail = Token(words[1], baseline: prior[1].reading)
        guard head.source.valid, tail.source.valid, head.end < 128, tail.end < 128,
              !head.conjunction, !head.attachedPrep, head.suffix.isEmpty,
              head.article || head.proper || (head.support && properNames.contains(head.stem)),
              !tail.conjunction, tail.independent, !tail.suffix.isEmpty,
              let verb = tail.verb, verb.tense == .past, verb.objects == 1, verb.subject,
              tail.key.hasSuffix("ت"), tail.manual != sukun else { return nil }
        let suffix: String
        switch head.number {
        case .dual: suffix = "هما"
        case .masculine: suffix = "هم"
        case .feminine: suffix = "هن"
        case .simple:
            let feminine = head.key.hasSuffix("ة") ||
                ["مريم","زينب","هند","سعاد","ليلى","سلمى","كتب","دروس","أبواب","رسائل"].contains(head.stem)
            let people = ["طلاب","تلاميذ","رجال","أطفال","ضيوف","علماء"].contains(head.stem)
            suffix = people ? "هم" : (feminine ? "ها" : "ه")
        case .fiveNoun: return nil
        }
        guard suffix == tail.suffix else { return nil }
        var (predicate, passive) = tail.finite(verb, mood: .nominative, governor: nil,
                                              connected: false, preferActive: true)
        guard !passive, predicate.state == fixed.ar,
              ArabicMarks.merge(words[1], predicate.reading, carrier: nil) != nil else { return nil }
        let nominative = complement(words[0], prior: prior[0], state: .nominative, role: topicRole,
            governor: nil, reason: ("الجملة الفعلية خبر المبتدأ، والضمير المفعول به يعود عليه.",
                                    "The verbal clause is the predicate. Its object pronoun refers back to this topic."),
            definite: true)
        let accusative = complement(words[0], prior: prior[0], state: .accusative,
            role: ("مفعول به لفعل محذوف", "Object of an implied verb"), governor: nil,
            reason: ("اشتغل الفعل المذكور بضمير الاسم السابق، فنُصب الاسم بفعل محذوف يفسّره المذكور.",
                     "The written verb already takes a pronoun as its object. A matching implied verb governs the preceding accusative."),
            definite: true)
        guard var noun = nominative ?? accusative else { return nil }
        if nominative != nil, let other = accusative {
            noun.uncertain = true
            noun.reason += " ويجوز النصب على الاشتغال."
            noun.reasonEN += " An accusative with an implied verb is also possible."
            if other.reading != noun.reading { noun.alternatives.append(other.reading) }
        }
        noun.illustrationIDs = ["36:39", "ibn.athir.resumption"]
        predicate.reason = nominative == nil
            ? "هذا الفعل يفسّر المحذوف، وضميره المتصل مفعول به."
            : "الجملة خبر، والضمير المتصل مفعول به يربطها بالمبتدأ."
        predicate.reasonEN = nominative == nil
            ? "This verb explains the implied verb. Its attached pronoun is the object."
            : "The clause is the predicate. Its object pronoun links it to the topic."
        predicate.uncertain = noun.uncertain || tail.manual == nil
        predicate.linkedReading = true
        predicate.cuts = [tail.end, tail.end + 1].filter { $0 > 0 }
        return [noun,predicate]
    }

    private static let objectPronouns = [
        "إياي":"إِيَّايَ", "إيانا":"إِيَّانَا", "إياك":"إِيَّاكَ", "إياكما":"إِيَّاكُمَا",
        "إياكم":"إِيَّاكُمْ", "إياكن":"إِيَّاكُنَّ", "إياه":"إِيَّاهُ", "إياها":"إِيَّاهَا",
        "إياهما":"إِيَّاهُمَا", "إياهم":"إِيَّاهُمْ", "إياهن":"إِيَّاهُنَّ"
    ]

    static func independentObject(_ words: [String], prior: [Decision]) -> [Decision]? {
        let pronoun = Spelling(words[0])
        guard words.count == 2, pronoun.valid, let standard = objectPronouns[pronoun.bare] else { return nil }
        let options = pronoun.bare == "إياك" ? [standard, "إِيَّاكِ"] : [standard]
        let compatible = options.compactMap { ArabicMarks.merge(words[0], $0, carrier: nil)?.full }
        guard let chosen = compatible.first else { return nil }
        let second = Spelling(words[1])
        guard second.valid, second.marks.count <= 128 else { return nil }
        let warning = pronoun.bare.hasPrefix("إياك") && second.bare.hasPrefix("وال")
        let head: Decision
        if warning {
            let noun = String(words[1].dropFirst())
            guard let conjunction = ArabicMarks.merge(String(words[1].prefix(1)), "وَ", carrier: nil),
                  var object = complement(noun, prior: prior[1], state: .accusative,
                      role: ("محذَّر منه", "Object of warning"), governor: nil,
                      reason: ("في هذا الوجه نُصب الاسم بفعل محذوف تقديره احذر.",
                               "On this analysis an implied verb meaning beware governs the accusative."),
                      definite: true) else { return nil }
            object.reading = conjunction.full + object.reading
            object.carrier = object.carrier.map { $0+1 }
            object.cuts = [1,3]
            object.uncertain = true
            head = object
        } else {
            let token = Token(words[1], baseline: prior[1].reading)
            let forms = ["أحترم":"أَحْتَرِمُ", "نحترم":"نَحْتَرِمُ", "نكرم":"نُكْرِمُ",
                         "نريد":"نُرِيدُ", "أريد":"أُرِيدُ", "أقصد":"أَقْصِدُ", "نقصد":"نَقْصِدُ",
                         "أعني":"أَعْنِي", "نعني":"نَعْنِي", "نعبد":"نَعْبُدُ", "أشكر":"أَشْكُرُ",
                         "نشكر":"نَشْكُرُ", "أحب":"أُحِبُّ", "نحب":"نُحِبُّ"]
            let verb = forms[second.bare].map {
                Verb($0, .present, 1, subject: true, ending: second.bare.hasSuffix("ي") ? .weak : .regular)
            } ?? token.verb
            guard let verb, verb.subject, verb.objects == 1, token.suffix.isEmpty,
                  !token.conjunction, !token.attachedPrep, !token.article,
                  verb.tense == .past || verb.tense == .present else { return nil }
            var (v, passive) = token.finite(verb, mood: .nominative, governor: nil,
                                           connected: false, preferActive: true)
            guard !passive, v.state != unknown.ar, !v.uncertain else { return nil }
            v.linkedReading = true
            head = v
        }
        let role = warning ? ("ضمير التحذير", "Pronoun of warning") : ("مفعول به مقدم", "Fronted direct object")
        let reason = warning
            ? ("في أسلوب التحذير ينصب الضميرَ فعلٌ محذوف وجوبًا.", "The warning uses an object pronoun governed by an obligatorily omitted verb.")
            : ("تقدّم المفعول به على فعله فانفصل الضمير.", "The object takes a separate pronoun because it precedes its verb.")
        guard var object = fixedMember(words[0], chosen, ("ضمير منفصل", "Independent pronoun"), role,
                ("في محل نصب", "In accusative position"), reason, governor: warning ? nil : 1,
                uncertain: warning || compatible.count > 1) else { return nil }
        object.alternatives = Array(compatible.dropFirst())
        return [object,head]
    }
}

// In an isolated short question the same bare spelling may introduce
// either a verb with a subject or a possessive nominal expression.
extension ArabicGrammar {
    static func interrogativeOrNegative(_ words: [String], prior: [Decision], asking: Bool) -> [Decision]? {
        guard (2...3).contains(words.count) else { return nil }
        let second = Token(words[1], baseline: prior[1].reading)
        guard second.source.valid, second.end < 128, second.suffix.isEmpty,
              !second.conjunction, !second.attachedPrep else { return nil }
        let tail = words.count == 3 ? Token(words[2], baseline: prior[2].reading) : nil
        if let tail, !tail.source.valid || tail.end >= 128 { return nil }

        func verbal() -> [Decision]? {
            guard !second.article, let candidate = second.verb, candidate.tense == .past,
                  candidate.subject == (tail == nil), !asking || candidate.objects == 1 else { return nil }
            var (verb, passive) = second.finite(candidate, mood: .nominative, governor: nil,
                                                connected: false, preferActive: true)
            guard verb.state != unknown.ar, !asking || !passive else { return nil }
            let why: Label = asking
                ? ("سُئل عن الشيء الذي وقع عليه الفعل فتقدّم اسم الاستفهام.",
                   "The question asks for the object of the verb, so the interrogative comes first.")
                : ("تنفي ما هنا وقوع الفعل الماضي ولا تغيّر إعراب الاسم بعده.",
                   "Here mā negates a past event without changing the case of the following noun.")
            guard var ma = fixedMember(words[0], "مَا", asking ? questionRole : particlePOS,
                asking ? ("مفعول به مقدم", "Fronted direct object") : ("ما النافية", "Negative mā"),
                asking ? ("في محل نصب", "In accusative position") : noRole, why,
                governor: asking ? 1 : nil) else { return nil }
            if asking { ma.illustrationIDs = ["2:133"] }
            verb.cuts = prior[1].cuts
            verb.linkedReading = true
            var result = [ma,verb]
            if let tail {
                guard let noun = complement(words[2], prior: prior[2], state: .nominative,
                    role: passive ? ("نائب فاعل", "Passive subject") : subjectRole, governor: 1,
                    reason: passive ? ("رُفع الاسم لنيابته عن الفاعل بعد المبني للمجهول.",
                                       "The passive verb takes a nominative deputy subject.")
                                    : ("أُسند الفعل إلى الاسم الظاهر بعده.",
                                       "This noun is the overt subject of the preceding verb."),
                    definite: tail.definite) else { return nil }
                result.append(noun)
            }
            return result
        }
        func nominal() -> [Decision]? {
            guard asking, second.nominal, second.caseEvidence.admits(.nominative),
                  tail == nil ? second.definite : (!second.article && !second.tanwin && knownNoun(second.stem)),
                  let ma = fixedMember(words[0], "مَا", questionRole, questionRole,
                       ("في محل رفع خبر مقدم","Fronted predicate"),
                       ("السؤال عن حقيقة الاسم الآتي.", "The question asks for the identity of what follows."))
            else { return nil }
            var topic = second.noun(Assignment(("مبتدأ مؤخر", "Delayed topic"), .nominative, 0,
                ("تقدّم الخبر للاستفهام.", "The interrogative predicate comes first.")), construct: tail != nil)
            guard topic.state == "مرفوع", topic.reason != spellingWarning.ar else { return nil }
            topic.linkedReading = true
            topic.cuts = prior[1].cuts
            var nominal = [ma, topic]
            if let tail {
                guard tail.definite, let part = complement(words[2], prior: prior[2], state: .genitive,
                    role: constructRole, governor: 1,
                    reason: ("أُضيف الاسم المسؤول عنه إلى هذا الاسم.",
                             "This noun completes the possessive construction in the question."),
                    definite: true) else { return nil }
                nominal.append(part)
            }
            return nominal
        }
        let action = verbal(), entity = nominal()
        guard var result = action ?? entity else { return nil }
        if action != nil, let other = entity {
            for i in result.indices {
                result[i].uncertain = true
                if result[i].reading != other[i].reading { result[i].alternatives.append(other[i].reading) }
            }
            result[0].reason += " ويحتمل اللفظ سؤالًا عن تركيب إضافي."
            result[0].reasonEN += " The spelling also admits a question about a possessive expression."
        }
        return result
    }

    static func conditionalWithOvertSubject(_ words: [String], prior: [Decision]) -> [Decision]? {
        guard words.count == 3 else { return nil }
        let head = Token(words[1], baseline: prior[1].reading)
        let tail = Token(words[2], baseline: prior[2].reading)
        guard head.source.valid, tail.source.valid, head.end < 128, tail.end < 128,
              head.article || head.proper, head.number == .simple, head.suffix.isEmpty,
              tail.simpleWord, !tail.conjunction, let verb = tail.verb, verb.tense == .past, !verb.subject
        else { return nil }
        var (visible, passive) = tail.finite(verb, mood: .nominative, governor: nil,
                                            connected: false, preferActive: true)
        guard visible.state == fixed.ar else { return nil }
        let role: Label = passive
            ? ("نائب فاعل لفعل محذوف", "Passive subject of an implied verb")
            : ("فاعل لفعل محذوف", "Subject of an implied verb")
        guard let particle = fixedMember(words[0], "إِذَا", ("ظرف", "Adverb"), ("إذا الشرطية", "Conditional idhā"),
            ("في محل نصب", "In accusative position"),
            ("ظرف لما يُستقبل متضمّن معنى الشرط.", "A temporal adverb introducing a condition.")),
           var noun = complement(words[1], prior: prior[1], state: .nominative, role: role,
                governor: nil, reason: ("على تقدير جملة فعلية بعد إذا، رُفع الاسم بفعل محذوف يفسّره ما بعده.",
                                        "On the verbal-clause analysis of idhā, the noun is governed by an implied verb explained by the next word."),
                definite: true) else { return nil }
        noun.uncertain = true
        noun.illustrationIDs = ["84:1"]
        visible.reason = "يفسّر الفعل المذكور الفعل المحذوف بعد إذا."
        visible.reasonEN = "This verb explains the omitted predicate following idhā."
        visible.linkedReading = true
        return [particle,noun,visible]
    }
}

// A prefix stops before the next word. A genitive can be a construct
// head, an inflected plural or a weak-final noun. Require an independent
// spelling cue before departing from the ordinary short-vowel rule.
extension ArabicGrammar {
    static func pendingGenitive(_ original: String, local: String, decision: Decision,
                                proposal: ArabicSentence.Reading) -> Decision? {
        guard decision.state == "مجرور", !decision.linkedReading,
              decision.role == "اسم مجرور" || decision.role == "مضاف إليه",
              !original.unicodeScalars.contains(where: EngineGlyph.isMark),
              decision.carrier == original.count-1, original.count >= 2, original.count <= 32,
              ArabicMarks.merge(original, proposal.full, carrier: nil)?.full == proposal.full else { return nil }
        let current = ArabicSelection.labels(local), proposed = ArabicSelection.labels(proposal.full)
        guard current.count == original.count, proposed.count == current.count,
              proposal.probabilities.count == current.count, current != proposed,
              proposed.indices.allSatisfy({ current[$0] == proposed[$0] || proposal.probabilities[$0] >= 0.80 })
        else { return nil }
        let word = Token(original, baseline: local)
        guard word.suffix.isEmpty, !word.proper, !word.support else { return nil }
        var d = decision
        let end = proposed.count-1
        let old = current[end] & 7, new = proposed[end] & 7
        if old == 3 && new == 6 && word.canPossess {
            // The proposed kasra and the previous kasratan both realize genitive.
            d.reason += " يُحتمل ابتداء إضافة، فأُبقيت الكسرة وعُرض التنوين للمراجعة."
            d.reasonEN += " A construct may follow. The nunated reading is also available."
        } else if old == 6 && new == 0 && word.article && word.key.hasSuffix("ي")
                    && proposed[end] == 0 && proposed[end-1] & 7 == 6 {
            d.sign = "الكسرة المقدرة"
            d.signEN = "Estimated kasra"
            d.carrier = nil
            d.reason += " قُدّرت الكسرة على ياء المنقوص."
            d.reasonEN += " The final long ī carries an estimated kasra."
        } else if old == 6 && new == 4 && word.article && word.key.hasSuffix("ين")
                    && word.key.count >= 5 && proposed[end-1] == 0 && proposed[end-2] & 7 == 6
                    && !knownNoun(word.key) && !ArabicSyntax.lexicalNun.contains(word.key)
                    && (proposed[end-2] >= 8 && word.key.hasSuffix("يين")
                        || word.key.first == "م" && proposed[word.start] & 7 == 5) {
            d.sign = yaSign.ar
            d.signEN = yaSign.en
            d.carrier = end-1
            d.reason += " ترجّح جمع المذكر السالم. تسبق نونَه المفتوحة ياءُ الجر."
            d.reasonEN += " A sound masculine plural is likely. The genitive yāʾ precedes the open nūn."
        } else { return nil }
        d.uncertain = true
        d.reading = proposal.full
        if !d.alternatives.contains(local) { d.alternatives.insert(local, at: 0) }
        return d
    }
}

// The lām before a predicate can strengthen an assertion. The spelling of
// the preceding subject distinguishes a retained accusative from a topic.
extension ArabicGrammar {
    static func predicateWithLam(_ words: [String], prior: [Decision]) -> [Decision]? {
        guard words.count == 3, let first = words[2].first, first.unicodeScalars.first == "ل",
              let lam = ArabicMarks.merge(String(first), "لَ", carrier: nil) else { return nil }
        let stem = String(words[2].dropFirst())
        let nominal = Token(stem, baseline: String(prior[2].reading.dropFirst()))
        var subject = Token(words[1], baseline: prior[1].reading)
        guard nominal.source.valid, subject.source.valid, nominal.end < 128, subject.end < 128,
              !subject.attachedPrep, !subject.conjunction, subject.nominal,
              subject.definite || (subject.support && properNames.contains(subject.stem)),
              nominal.simpleWord, !nominal.conjunction, nominal.adjective,
              nominal.caseEvidence.admits(.nominative) else { return nil }
        if subject.key.hasSuffix("ين") && (subject.number == .dual || subject.number == .masculine)
            && (nominal.number == .dual || nominal.number == .masculine) {
            subject.number = nominal.number
        }
        func option(light: Bool) -> [Decision]? {
            let state: Case = light ? .nominative : .accusative
            let connected = subject.beginsWithWasl && !words[0].unicodeScalars.contains(sukun)
            let form = light ? (connected ? "إِنِ" : "إِنْ") : "إِنَّ"
            let explanation: Label = light
                ? ("خُفّفت إن وأُهملت. فبقي المبتدأ والخبر مرفوعين، ودخلت اللام الفارقة على الخبر.",
                   "Lightened in leaves the topic and predicate nominative. The distinguishing lām signals affirmation.")
                : ("نصبت إنّ اسمها ورفعت خبرها. واللام المزحلقة للتوكيد ولا تجرّ الاسم.",
                   "Inna governs an accusative subject and a nominative predicate. The lām reinforces the statement.")
            guard subject.caseEvidence.admits(state),
                  var particle = fixedMember(words[0], form, particlePOS,
                      light ? ("إن المخففة", "Lightened in") : ("حرف ناسخ", "Governing particle"),
                      noRole, explanation) else { return nil }
            if light && connected {
                particle.reason += " كُسرت النون للوصل."
                particle.reasonEN += " Nūn takes a connecting kasra."
            }
            var firstNoun = subject.noun(Assignment(light ? topicRole : ("اسم إن","Subject of inna"),
                                             state, light ? nil : 0, explanation), construct: false)
            var lastNoun = nominal.noun(Assignment(light ? predicateRole : ("خبر إن","Predicate of inna"),
                                            .nominative, light ? 1 : 0, explanation), construct: false)
            guard firstNoun.state == state.label.ar, lastNoun.state == "مرفوع",
                  firstNoun.reason != spellingWarning.ar, lastNoun.reason != spellingWarning.ar else { return nil }
            firstNoun.cuts = prior[1].cuts
            lastNoun.reading = lam.full + lastNoun.reading
            lastNoun.carrier = lastNoun.carrier.map { $0+1 }
            lastNoun.cuts = [1]
            firstNoun.linkedReading = true
            lastNoun.linkedReading = true
            if light {
                particle.illustrationIDs = ["20:63","aqil.light"]
                lastNoun.illustrationIDs = particle.illustrationIDs
            }
            return [particle,firstNoun,lastNoun]
        }
        let heavy = option(light:false), light = option(light:true)
        guard var result = heavy ?? light else { return nil }
        if heavy != nil, let other = light {
            for i in result.indices {
                result[i].uncertain = true
                if result[i].reading != other[i].reading { result[i].alternatives.append(other[i].reading) }
            }
        }
        return result
    }

    static func sufficientWithBa(_ words: [String], prior: [Decision]) -> [Decision]? {
        guard words.count == 3, words[1].first?.unicodeScalars.first == "ب" else { return nil }
        let name = Token(words[1], baseline: prior[1].reading)
        let qualifier = Token(words[2], baseline: prior[2].reading)
        guard name.source.valid, qualifier.source.valid, name.end < 128, qualifier.end < 128,
              name.attachedPrep, name.nominal, name.definite, name.caseEvidence.admits(.genitive),
              qualifier.simpleWord, !qualifier.conjunction, !qualifier.definite,
              qualifier.caseEvidence.admits(.accusative), knownNoun(qualifier.stem) else { return nil }
        let linked = words[0].first?.unicodeScalars.first == "و"
        guard var verb = fixedMember(words[0], linked ? "وَكَفَى" : "كَفَى",
                ("فعل ماض","Perfect verb"), ("فعل ماض","Perfect verb"), fixed,
                ("فعل ماض مبني على فتح مقدّر على الألف.",
                 "A perfect verb with an estimated final fatḥa on alif.")) else { return nil }
        verb.sign = "الفتح المقدّر"
        verb.signEN = "Estimated fatha"
        verb.cuts = linked ? [1] : []
        var subject = name.noun(Assignment(subjectRole, .genitive, 0,
            ("الباء زائدة في فاعل كفى، فجرّته لفظًا وبقي في محل رفع.",
             "The bāʾ gives the subject of kafā a genitive form while it remains in nominative position.")),
             construct: false)
        guard subject.state == "مجرور", subject.reason != spellingWarning.ar else { return nil }
        subject.state = "مجرور لفظًا مرفوع محلًّا"
        subject.stateEN = "Genitive in form, nominative in position"
        subject.cuts = prior[1].cuts
        let alternative = qualifier.adjective || ["واعظ","شاهد","شهيد","عليم"].contains(qualifier.stem)
        let reason: Label = alternative
            ? ("يبيّن المنصوب جهة الكفاية. ويحتمل الحال إذا أُريد وصف الهيئة.",
               "The accusative specifies the respect in which something suffices. A circumstantial reading is also possible.")
            : ("يبيّن المنصوب جهة الكفاية.", "The accusative identifies the respect in which something suffices.")
        var complement = qualifier.noun(Assignment(("تمييز","Specification"),.accusative,0,reason,
                                                    uncertain: alternative), construct: false)
        guard complement.state == "منصوب", complement.reason != spellingWarning.ar else { return nil }
        subject.linkedReading = true
        complement.linkedReading = true
        subject.illustrationIDs = ["4:70"]
        complement.illustrationIDs = ["4:70"]
        return [verb,subject,complement]
    }
}

extension ArabicGrammar {
    /// Keep the lexical scope of the complete-clause rules local. A noun that
    /// is also a verb elsewhere must not change the classification of a fragment.
    private static let clauseNouns = forms("""
        نَاس فَقِير نَهْر لَيْل مَدِينَة مَسَافَة طَائِر حَجَر تِلْمِيذ فَرِيق وَفْد صَوْت كُرَة لَاعِب جُنْدِيّ عَدُوّ مَرِيض طَبِيب
        شَاعِر قَصِيدَة مَطَر بَرْد مَاء دَوَاء رِيح نَار زَهْر نَبَات ظَلَام نُور
        تَعَب حَارِس سَائِق بَاحِث مَرْكَب شَاطِئ نِيل قَمَر سُور شَمْس غُرُوب
        سِكَّة شَارِع ثَوْب غُصْن جَيْش قَائِد بَلَد سَفِينَة لِسَان فَهْم نَجَاح
        """)
    static func clauseNoun(_ raw: String, prior: Decision, state: ArabicCase,
                           role: (String, String), head: Int?, reason: (String, String),
                           prefixed: Bool = false) -> Decision? {
        let t = Token(raw, baseline: prior.reading)
        guard t.source.valid, t.end < 64, t.nominal, t.definite, !t.conjunction, !t.tanwin,
              t.attachedPrep == prefixed, t.caseEvidence.admits(state),
              let form = nominalForms[t.stem] ?? clauseNouns[t.stem] else { return nil }
        var d = t.noun(Assignment(role, state, head, reason), construct: false, lexicalForm: form)
        guard d.state == state.label.ar, d.reason != spellingWarning.ar,
              let reading = ArabicMarks.merge(raw, d.reading, carrier: d.carrier) else { return nil }
        d.reading = reading.full
        d.linkedReading = true
        d.cuts = (prefixed ? [1] : []) + (t.suffix.isEmpty ? [] : [t.end + 1])
        return d
    }
}

extension ArabicGrammar {
    /// Project the original sukūn of a positively identified linking vowel.
    /// Do not infer sukūn from a kasra alone. In particular the kasra of a
    /// pronoun and the vowel left by deletion of a weak letter stay intact.
    static func unlinked(_ reading: String, decision d: Decision,
                         source: String, following: String) -> (String, Unicode.Scalar)? {
        guard d.hasResolvedRole, d.reading == reading, let final = reading.last?.unicodeScalars,
              let vowel = final.first(where: ArabicMarks.short), vowel == kasra || vowel == fatha,
              final.count == 2, let last = final.first, let typed = source.last?.unicodeScalars,
              typed.count == 1, typed.first == last, let next = following.unicodeScalars.first,
              next == "ا", Token(following, baseline: following).beginsWithWasl else { return nil }
        let preposition = d.role == "حرف جر" && reading.hasSuffix("مِنَ")
        let interrogative = d.role == questionRole.ar && reading.hasSuffix("مَنِ")
        let verb = vowel == kasra && d.carrier == source.count-1 && d.sign.contains("السكون")
            && (d.state == "مجزوم" || d.pos == "فعل أمر")
        let feminine = vowel == kasra && last == "ت" && d.pos.hasPrefix("فعل ماض")
            && d.sign.contains("الفتح") && reading.dropLast().last?.unicodeScalars.contains(fatha) == true
        guard preposition || interrogative || verb || feminine else { return nil }
        var result = String(reading.dropLast())
        result.unicodeScalars.append(last)
        result.unicodeScalars.append(sukun)
        return (result, vowel)
    }
}
