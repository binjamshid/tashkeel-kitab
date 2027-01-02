import Foundation

extension ArabicClause {
    private static let movements = [
        "سار": "سَارَ", "مشى": "مَشَى", "ركض": "رَكَضَ", "انطلق": "اِنْطَلَقَ",
        "جاء": "جَاءَ", "حضر": "حَضَرَ", "عاد": "عَادَ", "خرج": "خَرَجَ", "دخل": "دَخَلَ"
    ]
    private static let withTa = ["سرت": "سِرْ", "مشيت": "مَشَيْ", "ركضت": "رَكَضْ", "انطلقت": "اِنْطَلَقْ"]
    private static let along: Set<String> = ["النهر", "النيل", "السور", "الشاطئ", "الطريق", "السكة"]
    private static let walkers: Set<String> = [
        "الضيف", "الرجل", "الولد", "الطفل", "الطالب", "المعلم", "المسافر", "الأب", "الأخ",
        "الكاتب", "الطبيب", "الصديق", "الأستاذ", "المهندس", "المدير", "زيد", "علي", "خالد", "محمد"
    ]
    private static let women: Set<String> = ["هند", "فاطمة", "زينب", "الطالبة", "البنت", "المعلمة", "الأخت", "الأم"]

    /// A following phrase may name the route, another participant, or
    /// the state of the participant. Require a complete predicate in the
    /// third case, and a pronoun linking back to the proposed referent.
    static func waw(_ words: [String], prior: [Decision], initial: String) -> [Decision]? {
        guard (2...4).contains(words.count),
              words[words.count == 4 ? 2 : words.count-1].unicodeScalars.first == "و" else { return nil }
        let keys = words.map(bare)
        var result = [Decision]()
        if let stem = withTa[initial], words.count <= 3 {
            let separate = words.count == 3
            let endings = separate ? ["تُ"] : ["تُ", "تَ", "تِ"]
            let forms = endings.compactMap { fit(words[0], stem + $0) }
            guard let chosen = forms.first else { return nil }
            var verb = item(chosen, past, past, fixed, ("السكون", "Sukūn"),
                ("بُني الماضي على السكون لاتصاله بتاء الفاعل.", "The past verb takes sukūn before the subject suffix."),
                carrier: stem.count-1, uncertain: forms.count > 1)
            verb.cuts = [stem.count]
            verb.alternatives = Array(forms.dropFirst())
            result.append(verb)
            if separate {
                guard let pronoun = fit(words[1], "أَنَا") else { return nil }
                result.append(item(pronoun, ("ضمير منفصل", "Independent pronoun"), ("توكيد لفظي", "Pronominal emphasis"),
                    ("في محل رفع", "Nominative position"), ("مبني", "Indeclinable"),
                    ("أكّد الضمير المنفصل تاء الفاعل، وحَسُن العطف بعد التوكيد.",
                     "The independent pronoun reinforces the suffix subject and licenses coordination."), head: 0))
            }
        } else {
            guard words.count >= 3 else { return nil }
            let female = women.contains(keys[1])
            let weakFeminine = female && initial == "مشت"
            let base = weakFeminine ? "مشى" : (initial.hasSuffix("ت") && female ? String(initial.dropLast()) : initial)
            guard let pastForm = movements[base], female || walkers.contains(keys[1]),
                  base != "مشى" || !female || weakFeminine else { return nil }
            let stem = weakFeminine ? String(pastForm.dropLast()) : pastForm
            let linked = keys[1].hasPrefix("ال") && words[0].last?.unicodeScalars.contains("ْ") != true
            guard let reading = fit(words[0], stem + (female ? (linked ? "تِ" : "تْ") : "")),
                  let actor = ArabicGrammar.clauseNoun(words[1], prior: prior[1], state: .nominative,
                    role: subject, head: 0, reason: subjectReason) else { return nil }
            let weak = base == "مشى"
            var verb = item(reading, past, past, fixed,
                weak ? ("الفتح المقدر", "Estimated fatha") : ("الفتح", "Fatha"),
                ("فعل ماضٍ أُسند إلى الفاعل الظاهر.", "A past verb with a following overt subject."),
                carrier: weak ? nil : stem.count-1)
            if female { verb.cuts = [stem.count] }
            if weakFeminine {
                verb.reason = "قُدّر الفتح على الألف المحذوفة عند اتصال الفعل بتاء التأنيث الساكنة."
                verb.reasonEN = "The fatha is estimated on the omitted final alif before the feminine suffix."
            }
            result += [verb, actor]
            if words.count == 4 {
                guard let state = circumstance(words, feminine: female) else { return nil }
                return result + state
            }
            guard ["سار", "مشى", "ركض", "انطلق"].contains(base) else { return nil }
        }
        let i = words.count-1
        let key = String(keys[i].dropFirst())
        let person = walkers.contains(key) || women.contains(key)
        guard (person || along.contains(key)), words[i].count > 1 else { return nil }
        let host = String(words[i].dropFirst())
        var options = [[Decision]]()
        // An overt subject or a separate reinforcing pronoun makes the
        // conjunct reading possible. A riverside does not take a walk.
        for coordinate in [true, false] {
            if coordinate && (!person || result.count < 2) { continue }
            let role: Label = coordinate ? ("معطوف", "Conjunct") : ("مفعول معه", "Accusative of accompaniment")
            let reason: Label = coordinate
                ? ("الواو للعطف في هذه القراءة، فشارك الاسمُ ما قبله في الفعل وتبعه في الرفع.",
                   "The second participant shares the action and follows the nominative subject.")
                : ("هذه واو المعيّة بمعنى «مع». نَصَب الفعلُ الاسمَ الدالّ على المصاحبة من غير إلزامه بالمشاركة في الفعل.",
                   "Wāw expresses accompaniment. The preceding verb assigns the accusative without requiring a second agent.")
            guard var noun = ArabicGrammar.clauseNoun(host, prior: prior[i], state: coordinate ? .nominative : .accusative,
                      role: role, head: coordinate ? (keys[1] == "أنا" ? 0 : 1) : 0, reason: reason),
                  let reading = fit(words[i], "وَ" + noun.reading) else { continue }
            if !coordinate { noun.illustrationIDs = ["10:71"] }
            noun.reading = reading
            noun.carrier = noun.carrier.map { $0 + 1 }
            noun.cuts = [1] + noun.cuts.map { $0 + 1 }
            noun.uncertain = noun.uncertain || person || words[i].last?.unicodeScalars.contains("َ") != true
            options.append([noun])
        }
        guard let partner = ranked(options) else { return nil }
        return result + partner
    }

    private static let attributes: [String: String] = {
        var words = [String: String]()
        for stem in ["مُطْمَئِنّ", "مُشْرِق", "فَرِح", "مَسْرُور", "حَزِين", "مُبْتَسِم", "بَاسِم", "مُتْعَب", "خَائِف", "سَعِيد", "ضَاحِك"] {
            words[bare(stem)] = stem + "ٌ"
            words[bare(stem) + "ة"] = stem + "َةٌ"
        }
        return words
    }()

    private static func circumstance(_ words: [String], feminine: Bool) -> [Decision]? {
        let key = bare(words[2])
        let isPronoun = key == (feminine ? "وهي" : "وهو")
        let bound = feminine ? "هَا" : "هُ"
        let subjectForm: String
        if isPronoun {
            subjectForm = feminine ? "وَهِيَ" : "وَهُوَ"
        } else {
            guard let body = ["قَلْب", "وَجْه"].first(where: { "و" + bare($0 + bound) == key }) else { return nil }
            subjectForm = "وَ" + body + "ُ" + bound
        }
        let attribute = bare(words[3])
        guard let start = fit(words[2], subjectForm), let predicate = attributes[attribute],
              attribute.hasSuffix("ة") == (isPronoun && feminine),
              let end = fit(words[3], predicate) else { return nil }
        let clause: Label = (
            "الواو للحال في هذا الوجه، والجملة الاسمية في محل نصب حال. يربطها الضمير بصاحب الحال، ويحتمل السياق الاستئناف.",
            "The pronoun links this nominal clause to the participant whose state it describes. A new sentence is also possible.")
        var topic = item(start, isPronoun ? ("ضمير", "Pronoun") : ("اسم", "Noun"), ("مبتدأ", "Topic"),
            isPronoun ? ("في محل رفع", "Nominative position") : ("مرفوع", "Nominative"),
            isPronoun ? ("مبني", "Indeclinable") : ("الضمة الظاهرة", "Visible damma"),
            clause, carrier: isPronoun ? nil : start.count-bound.count-1, uncertain: true)
        topic.illustrationIDs = ["4:43"]
        topic.cuts = isPronoun ? [1] : [1, start.count-bound.count]
        let comment = item(end, ("اسم", "Noun"), ("خبر", "Predicate"), ("مرفوع", "Nominative"),
            ("الضمة الظاهرة", "Visible damma"),
            ("رُفع خبر المبتدأ داخل الجملة، وإن كان محلّ الجملة كلّها النصب على الحال.",
             "The predicate is nominative inside the clause even when the clause has an accusative circumstantial function."),
            head: 2, carrier: end.count-1, uncertain: true)
        return [topic, comment]
    }
}
