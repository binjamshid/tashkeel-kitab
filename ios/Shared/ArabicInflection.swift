import Foundation

/// Refine a clause's noun endings without changing its bases or reparsing verbs.
/// A case belongs to the syntactic role. Its sign can be a different vowel,
/// a letter, or an estimated vowel with no printable carrier.
enum ArabicInflection {
    private typealias Decision = ArabicGrammar.Decision
    private typealias Label = (ar: String, en: String)

    private enum Case: String {
        case nominative = "مرفوع", accusative = "منصوب", genitive = "مجرور"
        var english: String {
            switch self {
            case .nominative: return "Nominative"
            case .accusative: return "Accusative"
            case .genitive: return "Genitive"
            }
        }
        var vowel: String {
            switch self {
            case .nominative: return "ُ"
            case .accusative: return "َ"
            case .genitive: return "ِ"
            }
        }
        var nunation: String {
            switch self {
            case .nominative: return "ٌ"
            case .accusative: return "ً"
            case .genitive: return "ٍ"
            }
        }
        func sign(estimated: Bool = false) -> Label {
            let names: Label
            switch self {
            case .nominative: names = ("الضمة", "ḍamma")
            case .accusative: names = ("الفتحة", "fatḥa")
            case .genitive: names = ("الكسرة", "kasra")
            }
            return (names.ar + (estimated ? " المقدرة" : " الظاهرة"),
                    (estimated ? "Estimated " : "Visible ") + names.en)
        }
    }

    private enum Family {
        case five, diptote, feminine, ordinary, bound
        case shortened, shortenedBound, defective, deleted, supported
        case numbered(pluralPossible: Bool, nun: Bool)
    }

    private struct Form {
        let stem: String
        let family: Family
    }

    // Only attested stems. In particular, neither final ات nor medial ا alone
    // licenses a substitute sign. No root is inferred by reversing affixes.
    private static let lexicon: [String: Form] = {
        var entries: [String: Form] = [:]
        func add(_ list: String, _ family: Family, endings: [String] = [""]) {
            for item in list.split(whereSeparator: \.isWhitespace) {
                let form = String(item)
                for ending in endings {
                    entries[bare(form) + ending] = Form(stem: form, family: family)
                }
            }
        }
        add("أَب أَخ حَم ف ذ", .five, endings: ["و", "ا", "ي"])
        add("""
            مَسَاجِد مَدَارِس مَصَابِيح مَفَاتِيح مَكَاتِب حَدَائِق رَسَائِل مَسَائِل مَنَازِل
            دَرَاهِم دَنَانِير شَوَارِع قَوَاعِد مَقَاعِد تَمَاثِيل مَصَانِع مَدَائِن مَلَاعِب
            مَوَاقِع مَوَاعِيد مَشَارِيع مَرَاكِز مَنَابِر مَطَارِح مَعَاهِد مَتَاحِف صَحَائِف
            """, .diptote)
        add("""
            مُعَلِّمَات مُهَنْدِسَات طَالِبَات طَبِيبَات كَاتِبَات مُوَظَّفَات مُسْلِمَات
            بَاحِثَات مُدَرِّسَات مُدِيرَات سَيَّارَات مَكْتَبَات جَامِعَات مُؤْمِنَات
            """, .feminine)
        add("فَتَى عَصَا مُسْتَشْفَى مَلْهَى مَسْعَى مَرْمَى مَبْنَى مَقْهَى مُنْتَدَى", .shortened)
        add("فَتَا مُسْتَشْفَا مَلْهَا مَسْعَا مَرْمَا مَبْنَا مَقْهَا مُنْتَدَا", .shortenedBound)
        for item in "قَاضِي مُحَامِي دَاعِي رَاعِي سَاعِي وَادِي نَادِي".split(separator: " ") {
            let form = String(item)
            add(form, .defective)
            add(String(form.dropLast()), .deleted)
            add(form, .supported, endings: ["ا"])
        }
        add("مَدْرَسَت مَدِينَت مَكْتَبَت حَدِيقَت جَامِعَت رِسَالَت سَيَّارَت قِصَّت غُرْفَت", .bound)
        let people = "مُعَلِّم مُهَنْدِس طَالِب طَبِيب كَاتِب مُوَظَّف مُسْلِم عَامِل بَاحِث مُدَرِّس مُدِير مُؤْمِن"
        let things = "كِتَاب قَلَم بَيْت بَاب مَسْجِد مَكْتَب فَصْل نَهْر دَرْس"
        add(people + " " + things, .ordinary)
        add("مَدْرَسَة مَدِينَة مَكْتَبَة حَدِيقَة جَامِعَة حِجَّة بَلَد قَرْيَة مَصْنَع مَعْهَد طُلَّاب عِلْم أَصْوَات أَبْيَات أَوْقَات", .ordinary)
        for nun in [false, true] {
            let ending = nun ? "ن" : ""
            add(people, .numbered(pluralPossible: true, nun: nun), endings: ["ا", "ي", "و"].map { $0 + ending })
            add(things + " مَدْرَسَت طَالِبَت مُعَلِّمَت مُهَنْدِسَت سَيَّارَت جَامِعَت",
                .numbered(pluralPossible: false, nun: nun), endings: ["ا" + ending, "ي" + ending])
        }
        return entries
    }()

    private static let marks = Set("ًٌٍَُِّْٰ".unicodeScalars)
    private static let vowels = Set("ًٌٍَُِْ".unicodeScalars)
    private static let suffixes = ["هما", "كما", "هم", "هن", "كم", "كن", "نا", "ها", "ه", "ك"]
    private static let sunLetters = Set("تثدذرزسشصضطظلن")

    private static func bare(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !marks.contains($0) }))
    }

    private struct Host {
        let form: Form
        let key: String
        let conjunction: String
        let prep: String
        let article: Bool
        let suffix: String

        var start: Int { conjunction.count + prep.count + (article ? (prep == "ل" ? 1 : 2) : 0) }
        var end: Int { start + key.count - 1 }
        var cuts: [Int] {
            var result = [Int]()
            if !conjunction.isEmpty { result.append(1) }
            if !prep.isEmpty { result.append(conjunction.count + 1) }
            if article { result.append(start) }
            if !suffix.isEmpty { result.append(end + 1) }
            return result
        }
        var prefix: String {
            var text = conjunction.isEmpty ? "" : conjunction + "َ"
            if !prep.isEmpty { text += prep + (prep == "ك" ? "َ" : "ِ") }
            if article {
                text += prep == "ل" ? "ل" : "ال"
                if let first = key.first, !sunLetters.contains(first) { text += "ْ" }
            }
            return text
        }
        var stem: String {
            let text = form.stem
            guard article, let first = key.first, sunLetters.contains(first) else { return text }
            return String(first) + "ّ" + String(text.unicodeScalars.dropFirst())
        }
    }

    private static func match(_ word: String) -> Host? {
        // Try the unsplit form first. The initial wāw in وادي is radical.
        for conjunction in ["", "و", "ف"] where conjunction.isEmpty || word.hasPrefix(conjunction) {
            let rest = word.dropFirst(conjunction.count)
            for prep in ["", "ب", "ك", "ل"] where prep.isEmpty || rest.hasPrefix(prep) {
                let body = rest.dropFirst(prep.count)
                let article = prep == "ل" ? "ل" : "ال"
                let definite = body.hasPrefix(article)
                let host = String(body.dropFirst(definite ? article.count : 0))
                func lookup(_ key: String, suffix: String) -> Host? {
                    guard let form = lexicon[key] else { return nil }
                    if case .five = form.family {
                        // فيه and فيك normally contain the preposition في.
                        if definite || (key == "في" && prep.isEmpty) || (key.first == "ذ" && !suffix.isEmpty) { return nil }
                    }
                    return Host(form: form, key: key, conjunction: conjunction, prep: prep, article: definite, suffix: suffix)
                }
                if let exact = lookup(host, suffix: "") { return exact }
                if !definite {
                    for suffix in suffixes where host.hasSuffix(suffix) {
                        if let found = lookup(String(host.dropLast(suffix.count)), suffix: suffix) { return found }
                    }
                }
            }
        }
        return nil
    }

    // Preserve the supplied scalar order within each cluster, including shadda
    // typed after a vowel. A lexical prediction never replaces a locked mark.
    private static func compatible(_ raw: String, _ proposed: String) -> String? {
        guard raw.count == proposed.count else { return nil }
        var text = ""
        for (offset, pair) in zip(raw, proposed).enumerated() {
            let (source, target) = pair
            let locked = source.unicodeScalars
            let inferred = target.unicodeScalars
            guard locked.first == inferred.first else { return nil }
            for mark in locked.dropFirst() where !inferred.contains(mark) {
                if mark == "ٰ" || (offset == 0 && locked.first == "ا" && mark == "َ") { continue }
                return nil
            }
            text.unicodeScalars.append(contentsOf: locked)
            for mark in inferred.dropFirst() where !locked.contains(mark) { text.unicodeScalars.append(mark) }
        }
        return text
    }

    private static func pronoun(_ suffix: String, front: Bool, raw: String) -> String {
        switch suffix {
        case "ه": return front ? "هِ" : "هُ"
        case "هم": return front ? "هِمْ" : "هُمْ"
        case "هن": return front ? "هِنَّ" : "هُنَّ"
        case "هما": return front ? "هِمَا" : "هُمَا"
        case "ها": return "هَا"
        case "ك": return raw.last?.unicodeScalars.contains("ِ") == true ? "كِ" : "كَ"
        case "كما": return "كُمَا"
        case "كم": return "كُمْ"
        case "كن": return "كُنَّ"
        case "نا": return "نَا"
        default: return ""
        }
    }

    private struct Assignment {
        let state: Case
        let role: Label
        let governor: Int?
    }

    private static func assignment(
        _ h: Host, at i: Int, complement: Bool, keys: [String], decisions: [Decision]
    ) -> Assignment? {
        let d = decisions[i]
        guard d.pos == "اسم" || d.pos == "غير محسوم" else { return nil }
        if complement { return Assignment(state: .genitive, role: ("مضاف إليه", "Construct complement"), governor: i - 1) }
        let genitive: Label = ("اسم مجرور", "Object of a preposition")
        if !h.prep.isEmpty { return Assignment(state: .genitive, role: genitive, governor: nil) }
        if d.uncertain && d.governor == nil && d.role == "مبتدأ" { return nil }
        if d.hasResolvedRole, let state = Case(rawValue: d.state) {
            return Assignment(state: state, role: (d.role, d.roleEN), governor: d.governor)
        }
        // A supplied ending can have invalidated the old surface without
        // invalidating an independently identified role.
        if d.state == "غير محسوم", d.hasResolvedRole {
            let state: Case
            switch d.role {
            case "اسم مجرور", "مضاف إليه": state = .genitive
            case "فاعل", "نائب فاعل", "مبتدأ", "مبتدأ مؤخر", "خبر": state = .nominative
            case "مفعول به", "مفعول به أول", "مفعول به ثان": state = .accusative
            default: return nil
            }
            return Assignment(state: state, role: (d.role, d.roleEN), governor: d.governor)
        }
        guard i > 0, h.conjunction.isEmpty, !d.hasResolvedRole, d.alternatives.isEmpty else { return nil }
        let previous = decisions[i - 1]
        guard !previous.uncertain else { return nil }
        if previous.role == "حرف جر", ["من", "عن", "إلى", "على", "في", "منذ", "مذ"].contains(keys[i - 1]) {
            return Assignment(state: .genitive, role: genitive, governor: i - 1)
        }
        // Only immediate frames with no competing open object/subject slot.
        guard previous.pos == "فعل ماض" else { return nil }
        switch keys[i - 1] {
        case "جاء", "جاءت", "حضر", "حضرت", "وصل", "وصلت", "نجح", "عاد", "سافر", "غاب":
            return Assignment(state: .nominative, role: ("فاعل", "Subject"), governor: i - 1)
        case "رأيت", "رأينا", "شاهدت", "قابلت", "زرت", "اشتريت":
            return Assignment(state: .accusative, role: ("مفعول به", "Direct object"), governor: i - 1)
        default: return nil
        }
    }

    private static func isConstruct(_ h: Host, at i: Int, hosts: [Host?], decisions: [Decision]) -> Bool {
        guard !h.article, h.suffix.isEmpty, decisions.indices.contains(i + 1) else { return false }
        let next = decisions[i + 1]
        if next.role == "مضاف إليه", next.governor == i { return true }
        // The upstream parser can miss both sides when a head has lost nūn
        // or is absent from its dictionary. Recover only a known definite noun.
        guard let noun = hosts[i + 1], noun.article, noun.prep.isEmpty, noun.conjunction.isEmpty,
              case .ordinary = noun.form.family, next.pos == "اسم",
              next.role == "مبتدأ" || next.role == "مبتدأ مؤخر" || next.role == "خبر" || !next.hasResolvedRole else { return false }
        switch h.form.family {
        case .numbered(_, false), .diptote, .defective, .feminine: return true
        default: return false
        }
    }

    private struct Realization {
        let body: String
        let sign: Label
        let carrier: Int?
        let reason: Label
        var front = false
    }

    private static func letter(_ value: Character) -> Label {
        switch value {
        case "ا": return ("الألف", "Alif")
        case "و": return ("الواو", "Wāw")
        default: return ("الياء", "Yāʾ")
        }
    }

    // nil means no applicable rule. An empty set means the required letters
    // are missing or inconsistent with the assigned case.
    private static func realize(
        _ h: Host, state: Case, construct: Bool, complement: Bool
    ) -> [Realization]? {
        let attached = !h.suffix.isEmpty
        let bound = construct || attached
        let indefinite = !bound && !h.article
        let stem = h.stem
        let final = h.key.last
        func visible(_ surface: Case, _ reason: Label) -> [Realization] {
            let mark = indefinite ? surface.nunation : surface.vowel
            return [Realization(body: stem + mark, sign: surface.sign(), carrier: h.end,
                                reason: reason, front: surface == .genitive)]
        }
        switch h.form.family {
        case .ordinary, .bound:
            guard attached || complement else { return nil }
            if attached && final == "ة" { return nil }
            return visible(state, attached
                ? ("تظهر حركة الإعراب قبل الضمير المتصل.", "The case vowel precedes the attached pronoun.")
                : ("جُرّ الاسم بالإضافة.", "The construct complement is genitive."))
        case .five:
            if !bound, ["أبي", "أخي", "حمي"].contains(h.key) {
                return [Realization(body: stem + "ِي", sign: state.sign(estimated: true), carrier: nil,
                    reason: ("قُدّرت الحركة لاشتغال المحل بكسرة المناسبة لياء المتكلم.",
                             "The vowel before first-person yāʾ is fixed at kasra, so case is estimated."))]
            }
            guard bound, let final else { return nil }
            let required: Character = state == .nominative ? "و" : state == .accusative ? "ا" : "ي"
            guard final == required else { return [] }
            return [Realization(body: stem + state.vowel + String(final), sign: letter(final), carrier: h.end,
                reason: ("هو من الأسماء الخمسة، وعلامة إعرابه الحرف عند الإضافة إلى غير ياء المتكلم.",
                         "One of the five nouns in construct takes a letter as its sign unless attached to first-person yāʾ."),
                front: final == "ي")]
        case .numbered(let pluralPossible, let nun):
            guard bound, let final else { return nil }
            guard !nun, (state == .nominative) == (final != "ي") else { return [] }
            let dual = Realization(body: stem + (final == "ا" ? "َا" : "َيْ"), sign: letter(final), carrier: h.end,
                reason: ("حُذفت نون المثنى للإضافة وبقي حرف الإعراب.",
                         "The dual drops its nūn in construct and retains the case letter."), front: final == "ي")
            if final == "ا" || !pluralPossible { return [dual] }
            let plural = Realization(body: stem + (final == "و" ? "ُو" : "ِي"), sign: letter(final), carrier: h.end,
                reason: ("حُذفت نون جمع المذكر السالم للإضافة وبقي حرف الإعراب.",
                         "The sound masculine plural drops its nūn in construct and retains the case letter."), front: final == "ي")
            return final == "و" ? [plural] : [plural, dual]
        case .shortened, .shortenedBound:
            if case .shortenedBound = h.form.family, !attached { return nil }
            if attached && final == "ى" { return [] }
            let body = indefinite ? String(stem.unicodeScalars.dropLast(2)) + "ً" + String(stem.suffix(1)) : stem
            return [Realization(body: body, sign: state.sign(estimated: true), carrier: nil,
                reason: ("تُقدّر الحركات على ألف المقصور للتعذر، ولا يدل تنوينه على النصب.",
                         "Case is estimated on final alif. Nunation on a shortened noun does not imply the accusative."))]
        case .deleted, .defective, .supported:
            if case .deleted = h.form.family {
                guard indefinite, state != .accusative else { return [] }
                return [Realization(body: String(stem.unicodeScalars.dropLast()) + "ٍ",
                    sign: state.sign(estimated: true), carrier: nil,
                    reason: ("حُذفت ياء المنقوص النكرة في الرفع والجر وبقي التنوين.",
                             "An indefinite defective noun drops final yāʾ in the nominative and genitive and retains nunation."))]
            }
            if case .supported = h.form.family {
                guard indefinite, state == .accusative else { return [] }
                return [Realization(body: stem + "ًا", sign: state.sign(), carrier: h.end - 1,
                    reason: ("ظهر النصب على الياء قبل ألف التنوين.",
                             "The accusative is visible on yāʾ before the support alif."))]
            }
            guard !indefinite else { return [] }
            if state == .accusative {
                return visible(state, ("تظهر الفتحة على ياء المنقوص في النصب.",
                                       "Accusative fatḥa is visible on the final yāʾ of a defective noun."))
            }
            return [Realization(body: stem, sign: state.sign(estimated: true), carrier: nil,
                reason: ("تثبت ياء المنقوص وتُقدّر عليها حركة الرفع أو الجر للثقل.",
                         "The retained yāʾ has an estimated nominative or genitive vowel."), front: true)]
        case .diptote:
            let surface: Case = state == .genitive && indefinite ? .accusative : state
            let reason: Label = indefinite
                ? ("صيغة منتهى الجموع لا تنوّن وتُجر بالفتحة إذا تجردت من أل والإضافة.",
                   "This diptote takes no nunation and takes fatḥa in the genitive without the article or a construct.")
                : ("تُجر صيغة منتهى الجموع بالكسرة مع أل أو الإضافة.",
                   "With the article or in construct, this diptote takes kasra in the genitive.")
            return [Realization(body: stem + surface.vowel, sign: surface.sign(), carrier: h.end,
                                reason: reason, front: surface == .genitive)]
        case .feminine:
            return visible(state == .accusative ? .genitive : state,
                ("يُرفع جمع المؤنث السالم بالضمة ويُنصب ويُجر بالكسرة.",
                 "The sound feminine plural takes ḍamma in the nominative and kasra in both the accusative and genitive."))
        }
    }

    static func refine(_ words: [String], decisions: [ArabicGrammar.Decision]) -> [ArabicGrammar.Decision] {
        guard words.count == decisions.count else { return decisions }
        let keys = words.map { $0.utf16.count <= 128 ? bare($0) : "" }
        let hosts = keys.map { (2...18).contains($0.count) ? match($0) : nil }
        var result = decisions
        var complementIndex: Int?
        for i in words.indices {
            guard let host = hosts[i] else { continue }
            let raw = words[i], old = decisions[i], complement = complementIndex == i
            guard bare(old.reading) == keys[i], raw.count == keys[i].count,
                  raw.allSatisfy({ unit in
                      let supplied = unit.unicodeScalars.dropFirst()
                      return Set(supplied).count == supplied.count && supplied.filter(vowels.contains).count <= 1
                  }),
                  let a = assignment(host, at: i, complement: complement, keys: keys, decisions: decisions) else { continue }
            let construct = isConstruct(host, at: i, hosts: hosts, decisions: decisions)
            guard let forms = realize(host, state: a.state, construct: construct, complement: complement) else { continue }

            var d = old
            d.role = a.role.ar
            d.roleEN = a.role.en
            d.governor = a.governor
            d.state = a.state.rawValue
            d.stateEN = a.state.english
            d.pos = "اسم"
            d.posEN = "Noun"
            d.cuts = Set(old.cuts + host.cuts).sorted()
            if case .five = host.form.family, !construct && host.suffix.isEmpty {
                d.cuts = Set(d.cuts + [host.end]).sorted()
            }
            let candidates = forms.compactMap { form -> (Realization, String)? in
                let tail = pronoun(host.suffix, front: form.front, raw: raw)
                guard let text = compatible(raw, host.prefix + form.body + tail) else { return nil }
                return (form, text)
            }
            guard let (chosen, reading) = candidates.first(where: { $0.1 == old.reading }) ?? candidates.first else {
                d.uncertain = true
                d.reading = raw
                d.sign = "غير محسوم"
                d.signEN = "Unresolved"
                d.carrier = nil
                if forms.isEmpty {
                    d.reason = "لا يوافق الرسم الإعراب المطلوب لهذه القراءة. راجع الحروف أو التحليل."
                    d.reasonEN = "The spelling does not fit the case required by this reading. Check the letters or the analysis."
                } else {
                    d.state = "غير محسوم"
                    d.stateEN = "Unresolved"
                    d.reason = "يتعارض الضبط المكتوب مع القراءة المقترحة، فحُفظ كما كُتب."
                    d.reasonEN = "The supplied marks conflict with the proposed reading and have been preserved."
                }
                result[i] = d
                continue
            }
            if construct { complementIndex = i + 1 }
            d.reading = reading
            d.sign = chosen.sign.ar
            d.signEN = chosen.sign.en
            d.carrier = chosen.carrier
            // A corrected sign alone cannot settle an ambiguous attachment.
            d.uncertain = candidates.count > 1 || (old.uncertain && old.hasResolvedRole
                && old.role == d.role && old.state == d.state && (old.sign == d.sign || !old.alternatives.isEmpty))
            for (_, alternative) in candidates where alternative != reading && !d.alternatives.contains(alternative) {
                d.alternatives.append(alternative)
            }
            if candidates.count > 1 {
                d.reason = "حُذفت النون للإضافة، وتحتمل الياء المثنى وجمع المذكر السالم."
                d.reasonEN = "The construct drops nūn. Yāʾ can mark either the dual or the sound masculine plural."
            } else {
                d.reason = chosen.reason.ar
                d.reasonEN = chosen.reason.en
            }
            if d.reading == old.reading, d.sign == old.sign, d.state == old.state, d.role == old.role,
               d.carrier == old.carrier, d.cuts == old.cuts, d.governor == old.governor,
               d.alternatives == old.alternatives, d.uncertain == old.uncertain { continue }
            result[i] = d
        }
        return result
    }
}
