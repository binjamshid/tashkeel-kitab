import Foundation

/// Match a complete numeral and its counted noun before changing either.
/// Only the input supplies hard marks. All indices are clause-local base offsets.
enum ArabicNumbers {
    private typealias Decision = ArabicGrammar.Decision
    private typealias Label = (ar: String, en: String)
    private static let marks = Set("ًٌٍَُِّْٰ".unicodeScalars)

    private static func bare(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !marks.contains($0) }))
    }

    /// Require even shadda and marks on long vowels to agree. Append new marks
    /// in place so a writer's original scalar order survives the overlay.
    private static func overlay(_ raw: String, _ proposal: String) -> String? {
        guard raw.count == proposal.count else { return nil }
        var result = ""
        for (source, target) in zip(raw, proposal) {
            let locked = source.unicodeScalars
            let expected = target.unicodeScalars
            guard locked.first == expected.first, Set(locked).count == locked.count,
                  locked.allSatisfy(expected.contains) else { return nil }
            result.unicodeScalars.append(contentsOf: locked)
            result.unicodeScalars.append(contentsOf: expected.filter { !locked.contains($0) })
        }
        return result
    }

    private enum Gender { case masculine, feminine }
    private enum Kind { case small, compound, decade, coordinated, scale }
    private enum Case: String, CaseIterable {
        case nominative = "مرفوع", accusative = "منصوب", genitive = "مجرور"
        var label: Label {
            switch self {
            case .nominative: return (rawValue, "Nominative")
            case .accusative: return (rawValue, "Accusative")
            case .genitive: return (rawValue, "Genitive")
            }
        }
        var position: Label {
            switch self {
            case .nominative: return ("مبني في محل رفع", "Indeclinable in nominative position")
            case .accusative: return ("مبني في محل نصب", "Indeclinable in accusative position")
            case .genitive: return ("مبني في محل جر", "Indeclinable in genitive position")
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
        var sign: Label {
            switch self {
            case .nominative: return ("الضمة الظاهرة", "Visible ḍamma")
            case .accusative: return ("الفتحة الظاهرة", "Visible fatḥa")
            case .genitive: return ("الكسرة الظاهرة", "Visible kasra")
            }
        }
    }

    // Gender belongs to the singular, including for non-human broken plurals.
    // Register inflections, never guess number from final ت, ات, ين or ا.
    private enum Declension { case regular, diptote, soundMasculine }
    private struct Noun {
        let stem: String
        let gender: Gender
        let plural: Bool
        let declension: Declension
        var support: Bool { !stem.hasSuffix("ة") && !stem.hasSuffix("اء") }
    }

    private static let nouns: [String: Noun] = {
        var entries = [String: Noun]()
        func add(_ list: String, _ gender: Gender, plural: Bool = false, declension: Declension = .regular) {
            for item in list.split(whereSeparator: \.isWhitespace) {
                let stem = String(item)
                let noun = Noun(stem: stem, gender: gender, plural: plural, declension: declension)
                let key = bare(stem)
                if declension == .soundMasculine {
                    entries[key + "ين"] = noun
                    entries[key + "ون"] = noun
                    continue
                }
                entries[key] = noun
                if !plural && noun.support { entries[key + "ا"] = noun }
            }
        }
        add("""
            رَجُل وَلَد طِفْل طَالِب مُعَلِّم مُهَنْدِس مُوَظَّف طَبِيب تِلْمِيذ عَامِل كَاتِب ضَيْف
            صَدِيق لَاعِب شَخْص كِتَاب دَفْتَر قَلَم بَيْت بَاب دَرْس فَصْل مَسْجِد مَكْتَب
            مِفْتَاح مِصْبَاح مَقْعَد يَوْم أُسْبُوع شَهْر عَام رِيَال دِرْهَم دِينَار مِتْر جُزْء
            """, .masculine)
        add("""
            اِمْرَأَة بِنْت فَتَاة طَالِبَة مُعَلِّمَة مُهَنْدِسَة مُوَظَّفَة طَبِيبَة تِلْمِيذَة
            سَيَّارَة دَرَّاجَة مَدْرَسَة مَكْتَبَة جَامِعَة مَدِينَة قَرْيَة غُرْفَة شَجَرَة
            حَدِيقَة قِصَّة رِسَالَة صَفْحَة كَلِمَة مَسْأَلَة آيَة سُورَة سَنَة سَاعَة دَقِيقَة لَيْلَة
            """, .feminine)
        add("""
            رِجَال أَوْلَاد أَطْفَال طُلَّاب طَلَبَة ضُيُوف عُمَّال أَشْخَاص كُتُب أَقْلَام بُيُوت
            أَبْوَاب دُرُوس فُصُول أَيَّام أَشْهُر شُهُور أَعْوَام رِيَالَات أَمْتَار أَجْزَاء
            """, .masculine, plural: true)
        add("""
            تَلَامِيذ أَطِبَّاء أَصْدِقَاء دَفَاتِر مَسَاجِد مَكَاتِب مَفَاتِيح مَصَابِيح مَقَاعِد
            أَسَابِيع دَرَاهِم دَنَانِير
            """, .masculine, plural: true, declension: .diptote)
        add("مُعَلِّم مُهَنْدِس مُوَظَّف عَامِل كَاتِب لَاعِب", .masculine,
            plural: true, declension: .soundMasculine)
        add("""
            نِسَاء بَنَات فَتَيَات طَالِبَات مُعَلِّمَات مُهَنْدِسَات مُوَظَّفَات طَبِيبَات تِلْمِيذَات
            سَيَّارَات دَرَّاجَات مَكْتَبَات جَامِعَات مُدُن غُرَف أَشْجَار قِصَص صَفَحَات كَلِمَات
            آيَات سُوَر سَنَوَات سَاعَات
            """, .feminine, plural: true)
        add("مَدَارِس حَدَائِق رَسَائِل مَسَائِل دَقَائِق", .feminine, plural: true, declension: .diptote)
        return entries
    }()

    private enum Ending {
        case ordinary, supported, dual, dualWithNun, decade, fixed, estimated, fixedEstimated
    }
    private struct Form {
        let kind: Kind
        let gender: Gender?
        let state: Case
        let first: String
        let ending: Ending
        let second: String?
    }

    // Generate the grammatical combinations once. Exact spelling selects
    // possible cases (اثنا / اثني, عشرون / عشرين), never the reverse.
    private static let forms: [String: [Form]] = {
        var index = [String: [Form]]()
        for state in Case.allCases {
            let raised = state == .nominative
            let direct = state == .accusative
            func add(_ kind: Kind, _ gender: Gender?, _ first: String, _ ending: Ending, _ second: String? = nil) {
                let key = bare(first) + (second.map { " " + bare($0) } ?? "")
                index[key, default: []].append(Form(kind: kind, gender: gender, state: state,
                                                   first: first, ending: ending, second: second))
            }
            for stem in ["مِئَة", "مِائَة", "أَلْف"] { add(.scale, nil, stem + state.vowel, .ordinary) }
            for stem in ["مِئَت", "مِائَت", "أَلْف"] {
                add(.scale, nil, stem + (raised ? "َا" : "َيْ"), .dual)
            }
            let decades = ["عِشْر", "ثَلَاث", "أَرْبَع", "خَمْس", "سِتّ", "سَبْع", "ثَمَان", "تِسْع"]
                .map { $0 + (raised ? "ُونَ" : "ِينَ") }
            for decade in decades { add(.decade, nil, decade, .decade) }
            for gender in [Gender.masculine, .feminine] {
                let masculine = gender == .masculine
                let ten = masculine ? "عَشَرَ" : "عَشْرَةَ"
                let two = (masculine ? "اِثْن" : "اِثْنَت") + (raised ? "َا" : "َيْ")
                add(.compound, gender, masculine ? "أَحَدَ" : "إِحْدَى", masculine ? .fixed : .fixedEstimated, ten)
                add(.compound, gender, two, .dual, ten)
                add(.small, gender, (masculine ? "عَشَرَة" : "عَشْر") + state.vowel, .ordinary)
                func coordinate(_ unit: String, _ ending: Ending) {
                    for decade in decades { add(.coordinated, gender, unit, ending, "وَ" + decade) }
                }
                func inflectUnit(_ stem: String) {
                    let support = direct && !stem.hasSuffix("ة")
                    coordinate(stem + state.nunation + (support ? "ا" : ""), support ? .supported : .ordinary)
                }
                inflectUnit(masculine ? "وَاحِد" : "وَاحِدَة")
                if !masculine { coordinate("إِحْدَى", .estimated) }
                coordinate(two + "نِ", .dualWithNun)
                for base in ["ثَلَاث", "أَرْبَع", "خَمْس", "سِتّ", "سَبْع", "ثَمَانِي", "تِسْع"] {
                    let stem = base + (masculine ? "َة" : "")
                    let weak = stem == "ثَمَانِي"
                    let estimated = weak && !direct
                    add(.small, gender, stem + (estimated ? "" : state.vowel), estimated ? .estimated : .ordinary)
                    add(.compound, gender, stem + "َ", .fixed, ten)
                    if !weak || direct { inflectUnit(stem) }
                }
            }
        }
        return index
    }()

    private struct Attachment {
        let role: Label
        let state: Case
        let governor: Int?
    }

    // An unfamiliar numeral may have reset the clause parser. In that case
    // recover only immediately adjacent, independently licensed governors.
    private static func attachment(_ i: Int, prefix: String, keys: [String], decisions: [Decision]) -> Attachment? {
        let genitive: Label = ("اسم مجرور", "Object of a preposition")
        if !prefix.isEmpty { return Attachment(role: genitive, state: .genitive, governor: nil) }
        guard i > 0 else { return nil }
        let previous = decisions[i - 1]
        guard !previous.uncertain else { return nil }
        if previous.role == "حرف جر", ["في", "من", "عن", "على", "إلى", "منذ", "مذ", "حتى"].contains(keys[i - 1]) {
            return Attachment(role: genitive, state: .genitive, governor: i - 1)
        }
        if previous.role == "ظرف", ["قبل", "بعد", "عند", "مع", "فوق", "تحت"].contains(keys[i - 1]) {
            return Attachment(role: ("مضاف إليه", "Construct complement"), state: .genitive, governor: i - 1)
        }
        if previous.role == "حرف ناسخ", ["إن", "أن", "كأن", "ليت", "لعل", "لكن"].contains(keys[i - 1]) {
            return Attachment(role: ("اسم " + keys[i - 1], "Subject of the accusative particle"),
                              state: .accusative, governor: i - 1)
        }
        if previous.pos.hasPrefix("فعل") {
            switch keys[i - 1] {
            case "جاء", "جاءت", "حضر", "حضرت", "وصل", "وصلت", "غاب", "نجح", "فاز", "عاد", "سافر", "خرج":
                return Attachment(role: ("فاعل", "Subject"), state: .nominative, governor: i - 1)
            case "رأيت", "رأينا", "قرأت", "قرأنا", "اشتريت", "شاهدت", "وجدت", "قابلت",
                 "زرت", "بعت", "كتبت", "كتبنا", "حفظت", "أخذت", "دفعت", "جمعت", "سمعت", "أكلت":
                guard !previous.reading.hasSuffix("تْ") else { return nil }
                return Attachment(role: ("مفعول به", "Direct object"), state: .accusative, governor: i - 1)
            default: break
            }
        }
        if i == 2 && previous.role == "اسم مجرور" && previous.governor == 0 && decisions[0].role == "حرف جر" {
            return Attachment(role: ("مبتدأ مؤخر", "Delayed topic"), state: .nominative, governor: 0)
        }
        if i == 1 && ["عندي", "لدي", "معي"].contains(keys[0]) {
            return Attachment(role: ("مبتدأ مؤخر", "Delayed topic"), state: .nominative, governor: 0)
        }
        let old = decisions[i]
        if let g = old.governor, g >= 0, g < i, !decisions[g].uncertain,
           ["مفعول به", "نائب فاعل", "مبتدأ مؤخر", "مضاف إليه"].contains(old.role),
           let state = Case(rawValue: old.state) {
            return Attachment(role: (old.role, old.roleEN), state: state, governor: g)
        }
        return nil
    }

    private static let unresolved: Label = ("غير محسوم", "Unresolved")

    private static func decision(_ reading: String, _ role: Label, _ state: Label, _ sign: Label,
                                 _ reason: Label, _ governor: Int?, _ carrier: Int?,
                                 cuts: [Int] = [], uncertain: Bool = false) -> Decision {
        Decision(reading: reading, role: role.ar, roleEN: role.en, state: state.ar, stateEN: state.en,
                 sign: sign.ar, signEN: sign.en, reason: reason.ar, reasonEN: reason.en, governor: governor,
                 carrier: carrier, root: nil, pattern: nil, pos: "اسم", posEN: "Noun", alternatives: [],
                 uncertain: uncertain, cuts: cuts)
    }

    private static func number(_ reading: String, _ form: Form, _ outer: Attachment?, cuts: [Int]) -> Decision {
        let last = reading.count - 1
        let c = form.state
        var state = c.label
        var sign = c.sign
        var carrier: Int? = last
        switch form.ending {
        case .ordinary: break
        case .supported: carrier = last - 1
        case .dual, .dualWithNun:
            carrier = form.ending == .dual ? last : last - 1
            sign = c == .nominative ? ("الألف", "Alif") : ("الياء", "Yāʾ")
        case .decade:
            carrier = last - 1
            sign = c == .nominative ? ("الواو", "Wāw") : ("الياء", "Yāʾ")
        case .fixed, .fixedEstimated:
            state = c.position
            sign = ("البناء على الفتح", "Fixed fatḥa")
            if form.ending == .fixedEstimated {
                carrier = nil
                sign = ("البناء على الفتح المقدر", "Estimated fixed fatḥa")
            }
        case .estimated:
            carrier = nil
            sign = (c.sign.ar.replacingOccurrences(of: "الظاهرة", with: "المقدرة"),
                    c.sign.en.replacingOccurrences(of: "Visible", with: "Estimated"))
        }
        var reason: Label
        switch form.kind {
        case .small:
            reason = ("يخالف العدد مفرد المعدود في التذكير والتأنيث، وهو مضاف فلا ينوّن.",
                      "The numeral has the opposite gender to the singular noun and takes no nunation in construct.")
        case .scale:
            reason = ("يضاف العدد إلى مفرد مجرور، وتحذف النون عند تثنيته للإضافة.",
                      "The scale takes a singular genitive complement. Its dual drops nūn in construct.")
        case .compound:
            reason = form.ending == .dual
                ? ("يعرب صدر اثني عشر إعراب المثنى دون نون، ويوافق الجزآن المعدود.",
                   "The first part of twelve inflects as a dual without nūn. Both parts agree with the noun.")
                : ("يبنى جزآ العدد المركب على الفتح، ويحدد العامل محل العدد كله.",
                   "Both parts have fixed fatḥa. The governor determines the case position of the whole number.")
        case .decade:
            reason = ("يرفع لفظ العقد بالواو وينصب ويجر بالياء، والفتحة على النون ثابتة.",
                      "Decades take wāw in the nominative and yāʾ otherwise. The final nūn has fixed fatḥa.")
        case .coordinated:
            reason = ("تعرب الآحاد بحسب العامل، ويعطف عليها لفظ العقد.",
                      "The governor determines the case of the unit. The coordinated decade shares that case.")
        }
        if !cuts.isEmpty {
            reason.ar += " جرّه حرف الجر المتصل."
            reason.en += " The prefixed preposition governs it."
        }
        if outer == nil {
            reason.ar += " يحتاج موقع العدد إلى سياق أوضح."
            reason.en += " More context is needed to establish the numeral’s role."
        }
        return decision(reading, outer?.role ?? unresolved, state, sign, reason, outer?.governor,
                        carrier, cuts: cuts, uncertain: outer == nil)
    }

    private static func continuation(_ reading: String, _ form: Form, head: Int) -> Decision {
        if form.kind == .coordinated {
            let sign: Label = form.state == .nominative ? ("الواو", "Wāw") : ("الياء", "Yāʾ")
            return decision(reading, ("معطوف", "Coordinated decade"), form.state.label, sign,
                            ("يتبع لفظ العقد الآحاد في الإعراب، وعلامته الحرف قبل النون.",
                             "The decade follows the unit in case, marked by the letter before nūn."),
                            head, reading.count - 2, cuts: [1])
        }
        return decision(reading, ("عجز العدد المركب", "Second part of a compound numeral"),
                        ("مبني", "Indeclinable"), ("البناء على الفتح", "Fixed fatḥa"),
                        ("يفتح آخر الجزء الثاني ويوافق المعدود في التذكير والتأنيث.",
                         "The second part has fixed fatḥa and agrees with the counted noun in gender."),
                        head, reading.count - 1)
    }

    private static func complement(_ raw: String, _ noun: Noun, _ kind: Kind, at i: Int) -> Decision? {
        guard noun.plural == (kind == .small) else { return nil }
        let construct = kind == .small || kind == .scale
        let support = !construct && noun.support
        let role: Label = construct ? ("مضاف إليه", "Construct complement") : ("تمييز", "Specification")
        let state: Case = construct ? .genitive : .accusative
        let ending: String
        let sign: Label
        var carrier = noun.stem.count - 1
        var reason: Label
        if kind == .small {
            reason = ("المعدود من ثلاثة إلى عشرة جمع مجرور بالإضافة.",
                      "Three through ten take a plural genitive complement.")
        } else if kind == .scale {
            reason = ("المعدود بعد المئة والألف مفرد مجرور بالإضافة.",
                      "Hundred and thousand take a singular genitive complement.")
        } else {
            reason = ("تمييز العدد من أحد عشر إلى تسعة وتسعين مفرد منصوب.",
                      "Eleven through ninety-nine take a singular accusative specification.")
        }
        switch noun.declension {
        case .regular:
            ending = construct ? "ٍ" : (support ? "ًا" : "ً")
            sign = state.sign
        case .diptote:
            ending = "َ"
            sign = Case.accusative.sign
            reason.ar += " جُرّ بالفتحة لأنه ممنوع من الصرف."
            reason.en += " This diptote marks the genitive with fatḥa."
        case .soundMasculine:
            ending = "ِينَ"
            sign = ("الياء", "Yāʾ")
            carrier += 1
            reason.ar += " جُرّ بالياء لأنه جمع مذكر سالم."
            reason.en += " The sound masculine plural takes genitive yāʾ."
        }
        guard let reading = overlay(raw, noun.stem + ending) else { return nil }
        if support {
            reason.ar += " يوضع تنوين الفتح قبل الألف."
            reason.en += " Accusative nunation falls before the supporting alif."
        }
        return decision(reading, role, state.label, sign, reason, kind == .compound ? i - 2 : i - 1, carrier)
    }

    private static let prefixes = ["", "بِ", "لِ", "كَ", "وَبِ", "وَلِ", "وَكَ", "فَبِ", "فَلِ", "فَكَ"]
        .map { (bare($0), $0) }

    private static func match(_ key: String, next: String) -> (prefix: String, forms: [Form], length: Int)? {
        for (letters, prefix) in prefixes where key.hasPrefix(letters) {
            let host = String(key.dropFirst(prefix.count))
            if let choices = forms[host + " " + next] { return (prefix, choices, 2) }
            // An ill-matched second part still belongs to this attempted
            // compound. Do not reinterpret it as an independent ten.
            if next == "عشر" || next == "عشرة" {
                let other = next == "عشر" ? "عشرة" : "عشر"
                if let choices = forms[host + " " + other] { return (prefix, choices, 2) }
            }
            if let choices = forms[host] { return (prefix, choices, 1) }
        }
        return nil
    }

    private static func inRange(_ i: Int, end: Int, keys: [String]) -> Bool {
        if end + 1 < keys.count && ["إلى", "حتى"].contains(keys[end + 1]) { return true }
        guard i > 0 else { return false }
        if keys[i - 1] == "بين" { return true }
        if ["إلى", "حتى"].contains(keys[i - 1]) {
            return keys[max(0, i - 5)..<(i - 1)].contains { $0 == "من" || forms[$0] != nil }
        }
        return false
    }

    static func refine(_ words: [String], decisions: [ArabicGrammar.Decision]) -> [ArabicGrammar.Decision] {
        guard words.count == decisions.count else { return decisions }
        let keys = words.map { $0.utf16.count <= 128 ? bare($0) : "" }
        var result = decisions
        var i = 0
        while i + 1 < words.count {
            guard let phrase = match(keys[i], next: keys[i + 1]) else { i += 1; continue }
            let end = i + phrase.length
            defer { i = end }
            guard end < words.count,
                  !inRange(i, end: end, keys: keys),
                  (i...end).allSatisfy({ bare(decisions[$0].reading) == keys[$0] }),
                  end + 1 == words.count || (!keys[end + 1].hasPrefix("ال")
                      && decisions[end + 1].role != "مضاف إليه" && decisions[end + 1].pos != "اسم علم")
            else { continue }

            let outer = attachment(i, prefix: phrase.prefix, keys: keys, decisions: decisions)
            // An isolated ألف قصة can also be a verb and its object. Never
            // take the parser's generic topic default for a governing cue.
            if outer == nil && (i != 0 || ["ألف", "ألفي", "ألفا"].contains(keys[i])) { continue }
            guard let noun = nouns[keys[end]] else {
                // The general parser can label any unknown -ا after a
                // quantity as a specification. Do not endorse that guess.
                if decisions[end].role == "تمييز", decisions[end].governor == end - 1,
                   !keys[end].isEmpty, forms[keys[end]] == nil {
                    result[end].uncertain = true
                    result[end].reason = "لم يُحسم نوع المعدود، فراجع علاقته بالعدد."
                    result[end].reasonEN = "The counted form is unknown. Check its attachment to the numeral."
                }
                continue
            }
            // Explicit fractions and homographs can share all the letters of
            // an unmarked count. Their lexical vowels outrank this analysis.
            if phrase.length == 1, phrase.prefix.isEmpty,
               ["خُمُس", "سُبُع", "سَبُع", "عُشْر", "أَلَّف", "أَلِف"].contains(where: {
                   words[i].unicodeScalars.starts(with: $0.unicodeScalars)
               }) { continue }
            let cuts = Array(0..<phrase.prefix.count).map { $0 + 1 }
            var candidates = [[Decision]]()
            for form in phrase.forms {
                guard (form.gender == nil || form.gender == noun.gender),
                      (outer == nil || outer?.state == form.state),
                      let counted = complement(words[end], noun, form.kind, at: end) else { continue }
                // Hamzat al-waṣl loses its vowel after an attached preposition.
                var first = form.first
                if !cuts.isEmpty && first.hasPrefix("اِ") { first = "ا" + String(first.dropFirst()) }
                guard let head = overlay(words[i], phrase.prefix + first) else { continue }
                var analysis = [number(head, form, outer, cuts: cuts)]
                if let second = form.second {
                    guard let reading = overlay(words[i + 1], second) else { continue }
                    analysis.append(continuation(reading, form, head: i))
                }
                analysis.append(counted)
                candidates.append(analysis)
            }
            guard let selected = candidates.first else {
                for j in i...end {
                    result[j] = decision(words[j], unresolved, unresolved, unresolved,
                        ("راجع موافقة العدد للمعدود والرسم والضبط، فقد حُفظ النص كما كُتب.",
                         "Check agreement, spelling and supplied marks. The original text was preserved."),
                        nil, nil, uncertain: true)
                }
                continue
            }
            for (offset, token) in selected.enumerated() {
                var d = token
                // A standalone phrase licenses its internal dependencies but
                // does not distinguish, for example, accusative from genitive.
                if candidates.contains(where: { $0[offset].state != token.state }) {
                    d.state = unresolved.ar
                    d.stateEN = unresolved.en
                    d.uncertain = true
                    for variant in candidates.map({ $0[offset] }) {
                        if variant.sign != token.sign {
                            d.sign = unresolved.ar
                            d.signEN = unresolved.en
                            d.carrier = nil
                        }
                        if variant.reading != token.reading && !d.alternatives.contains(variant.reading) {
                            d.alternatives.append(variant.reading)
                        }
                    }
                    if !d.alternatives.isEmpty {
                        d.alternatives.insert(token.reading, at: 0)
                        d.reading = words[i + offset]
                    }
                }
                result[i + offset] = d
            }
        }
        return result
    }
}
