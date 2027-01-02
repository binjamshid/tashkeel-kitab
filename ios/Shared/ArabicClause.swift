import Foundation

/// Resolve short clauses only when their dependent forms also agree. Pairs of
/// forms license an analysis. An accusative alif or a shared root alone cannot.
enum ArabicClause {
    typealias Decision = ArabicGrammar.Decision
    typealias Label = (String, String)

    static func analyze(_ words: [String], prior: [Decision], initial: String) -> [Decision]? {
        guard (2...5).contains(words.count), prior.count == words.count,
              words.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 64 }) else { return nil }
        if initial == "لولا" { return lawla(words, prior: prior) }
        if let response = request(words, prior: prior, initial: initial) { return response }
        if let joined = waw(words, prior: prior, initial: initial) { return joined }
        return verbalNoun(words, prior: prior, initial: initial)
    }

    static func bare(_ s: String) -> String {
        String(s.unicodeScalars.filter { !EngineGlyph.isMark($0) })
    }

    /// Ordinary merge allows an extra supplied mark in a partial prediction.
    /// A fully specified construction also needs to rule out an extra shadda
    /// or a short vowel where the lexical template requires a long vowel.
    static func fit(_ raw: String, _ proposed: String) -> String? {
        guard let merged = ArabicMarks.merge(raw, proposed, carrier: nil),
              merged.full == proposed else { return nil }
        return merged.full
    }

    static func item(_ text: String, _ pos: Label, _ role: Label, _ state: Label, _ sign: Label,
                     _ reason: Label, head: Int? = nil, carrier: Int? = nil, root: String? = nil,
                     pattern: String? = nil, uncertain: Bool = false) -> Decision {
        var d = Decision(reading: text, role: role.0, roleEN: role.1, state: state.0, stateEN: state.1,
                         sign: sign.0, signEN: sign.1, reason: reason.0, reasonEN: reason.1,
                         governor: head, carrier: carrier, root: root, pattern: pattern,
                         pos: pos.0, posEN: pos.1, alternatives: [], uncertain: uncertain)
        d.linkedReading = true
        return d
    }

    static let fixed = ("مبني", "Indeclinable")
    static let fatha = ("الفتحة الظاهرة", "Visible fatha")
    static let subject = ("فاعل", "Subject")
    static let object = ("مفعول به", "Direct object")
    static let past = ("فعل ماض", "Past verb")
    static let subjectReason = ("أُسند الفعل إليه فارتفع على الفاعلية.", "The verb is predicated of this nominative subject.")
    static let objectReason = ("وقع عليه فعل الفاعل، فنُصب مفعولًا به.", "The action falls on this accusative direct object.")

    /// Keep alternatives coherent. Choosing a case on either noun forces
    /// the next analysis to re-check all members against the supplied marks.
    static func ranked(_ options: [[Decision]]) -> [Decision]? {
        guard var best = options.first else { return nil }
        for row in options.dropFirst() where row.count == best.count {
            for i in best.indices where row[i].reading != best[i].reading || row[i].role != best[i].role {
                best[i].uncertain = true
                let other = row[i].reading
                if other != best[i].reading && !best[i].alternatives.contains(other) {
                    best[i].alternatives.append(other)
                }
            }
        }
        return best
    }
}

private extension ArabicClause {
    struct Predicate {
        let past: String
        let source: String
        let root: String
        let transitive: Bool
        var pattern: String?
        var sourcePattern: String?
        var counted: String?
    }

    /// Simple verbal nouns are lexical. For the productive strong forms,
    /// the two templates share all three radical positions. Resolve valency
    /// from the listed use, not from the mere presence of a prefix.
    static let predicates: [String: Predicate] = {
        var result = [String: Predicate]()
        func add(_ past: String, _ source: String, _ root: String, _ transitive: Bool,
                 count: String? = nil, patterns: (String, String)? = nil) {
            result[bare(past)] = Predicate(past: past, source: source, root: root, transitive: transitive,
                                           pattern: patterns?.0, sourcePattern: patterns?.1, counted: count)
        }
        add("ضَرَبَ", "ضَرْب", "ضرب", true, count: "ضَرْبَتَيْنِ")
        add("قَرَأَ", "قِرَاءَة", "قرأ", true, count: "قِرَاءَتَيْنِ")
        add("شَرَحَ", "شَرْح", "شرح", true)
        add("كَتَبَ", "كِتَابَة", "كتب", true)
        add("فَتَحَ", "فَتْح", "فتح", true)
        add("حَفِظَ", "حِفْظ", "حفظ", true)
        add("طَلَبَ", "طَلَب", "طلب", true)
        add("شَكَرَ", "شُكْر", "شكر", true)
        add("فَرِحَ", "فَرَح", "فرح", false)
        add("سَارَ", "سَيْر", "سير", false)
        add("وَقَفَ", "وُقُوف", "وقف", false)
        add("سَكَتَ", "سُكُوت", "سكت", false)
        add("جَلَسَ", "جُلُوس", "جلس", false, count: "جَلْسَتَيْنِ")
        add("قَفَزَ", "قَفْز", "قفز", false, count: "قَفْزَتَيْنِ")
        add("رَكَضَ", "رَكْض", "ركض", false)
        add("سَجَدَ", "سُجُود", "سجد", false, count: "سَجْدَتَيْنِ")
        add("تَحَدَّثَ", "تَحَدُّث", "حدث", false)
        add("سَافَرَ", "سَفَر", "سفر", false)
        func derived(_ verb: String, _ source: String, _ roots: String, transitive: Bool) {
            for r in roots.split(separator: " ") {
                let radicals = Array(r.unicodeScalars)
                func realize(_ template: String) -> String {
                    let map: [Unicode.Scalar: Unicode.Scalar] = ["ف": radicals[0], "ع": radicals[1], "ل": radicals[2]]
                    return String(String.UnicodeScalarView(template.unicodeScalars.map { map[$0] ?? $0 }))
                }
                add(realize(verb), realize(source), String(r), transitive, patterns: (verb, source))
            }
        }
        derived("فَعَّلَ", "تَفْعِيل", "رتب نظم قدم قسم سلم كسر حطم درب كبر صغر حسن عدل", transitive: true)
        derived("أَفْعَلَ", "إِفْعَال", "كرم رسل غلق همل نجز كمل دخل خرج حضر سمع تقن ضرم", transitive: true)
        derived("اِنْفَعَلَ", "اِنْفِعَال", "كسر فتح قطع قسم قلب غلق شغل", transitive: false)
        derived("اِفْتَعَلَ", "اِفْتِعَال", "جهد نصر رفع جمع قرب حفل", transitive: false)
        derived("اِسْتَفْعَلَ", "اِسْتِفْعَال", "قبل خرج عمل طلب خدم حفظ نسخ بعد حسن", transitive: true)
        derived("اِسْتَفْعَلَ", "اِسْتِفْعَال", "سلم غرق", transitive: false)
        return result
    }()

    static let modifiers: [String: String] = {
        var result = [String: String]()
        for stem in ["حَسَن", "شَدِيد", "مَتِين", "كَبِير", "عَظِيم", "جَمِيل", "حَارّ", "طَوِيل", "سَرِيع",
                     "وَاضِح", "جَيِّد", "صَحِيح", "بَلِيغ", "صَادِق", "مُفَصَّل", "دَقِيق", "كَامِل", "عَمِيق"] {
            for form in [stem + "ًا", stem + "َةً"] { result[bare(form)] = form }
        }
        for form in ["مُتَأَنِّيَةً", "مُعَبِّرَةً", "مُتْقَنَةً"] { result[bare(form)] = form }
        return result
    }()

    /// A motive names a mental cause shared by the actor at the time
    /// of the act. Keep this interpretation tentative even with a lām phrase.
    static let motives: [String: (reading: String, actions: Set<String>)] = [
        "احتراما": ("اِحْتِرَامًا", ["وقف", "سكت", "جلس"]),
        "إجلالا": ("إِجْلَالًا", ["وقف", "سكت"]),
        "تقديرا": ("تَقْدِيرًا", ["وقف", "سكت"]),
        "طلبا": ("طَلَبًا", ["اجتهد", "سافر", "سار"]),
        "حبا": ("حُبًّا", ["اجتهد", "سافر", "سكت"]),
        "خوفا": ("خَوْفًا", ["وقف", "سكت", "ركض", "سافر"]),
        "رغبة": ("رَغْبَةً", ["اجتهد", "سافر", "سكت"])
    ]
    static let intentional = Set("رجل تلميذ طالب طفل ولد معلم أستاذ مسافر شاعر ضيف زيد خالد محمد علي باحث طبيب فتى أب أخ كاتب مدير حارس عامل بنت هند زينب فاطمة طالبة معلمة لاعبة كاتبة قارئ طبيبة".split(separator: " ").map(String.init))

    static func stem(_ s: String) -> String {
        s.hasPrefix("ال") ? String(s.dropFirst(2)) : s
    }

    static let female = Set("بنت هند زينب فاطمة طالبة معلمة لاعبة كاتبة طبيبة ممرضة أخت أم مسافرة".split(separator: " ").map(String.init))
    static let inanimate = Set("قصة كتاب كتب درس قصيدة باب زجاج ثوب كرة نص واجب رسالة شجرة بيت".split(separator: " ").map(String.init))

    static func verbalNoun(_ words: [String], prior: [Decision], initial: String) -> [Decision]? {
        let hasTa = initial.hasSuffix("ت") && predicates[initial] == nil
        let key = hasTa ? String(initial.dropLast()) : initial
        guard let action = predicates[key] else { return nil }
        let names = words.map(bare)
        let liaison = names[1].hasPrefix("ال")
        let ta = action.past + (liaison && words[0].last?.unicodeScalars.contains("ْ") != true ? "تِ" : "تْ")
        let feminineTa = hasTa && female.contains(stem(names[1])) && fit(words[0], ta) != nil
            && words[1].last?.unicodeScalars.contains("َ") != true
        let attached = hasTa && !feminineTa
        // The hollow stem changes in سرتُ. Do not silently drop its alif.
        guard !attached || key != "سار" else { return nil }
        let last = words.count - 1
        let adjective = modifiers[names[last]]
        let prep = names[last].hasPrefix("ل") && words.count >= 3
        let index = adjective != nil || prep ? last-1 : last
        let arguments = index - 1
        let minimum = attached ? 0 : 1
        guard (minimum...minimum + (action.transitive ? 1 : 0)).contains(arguments) else { return nil }
        let noun = names[index]
        let counted = action.counted.map { bare($0) == noun } ?? false
        let motive = motives[noun].flatMap { $0.actions.contains(key) ? $0.reading : nil }
        guard !prep || motive != nil, adjective == nil || (!counted && motive == nil) else { return nil }
        let source = action.source
        let feminine = source.hasSuffix("ة")
        let form: String
        let role: Label
        let reason: Label
        if let motive {
            guard attached || intentional.contains(stem(names[1])) else { return nil }
            form = motive
            role = ("مفعول لأجله", "Accusative of purpose")
            reason = ("إن أُريد به بيان علة الفعل فهو مفعول لأجله لاتحاد الفاعل والزمن مع عامله. راجع قصد المتكلم.",
                      "A motive is possible if it explains why the same person acted at that time. Check the intended meaning.")
        } else {
            role = ("مفعول مطلق", "Cognate accusative")
            if counted, let dual = action.counted {
                form = dual
                reason = ("جاء المصدر لبيان العدد، فقد وقع الفعل مرّتين. نُصب بالياء لأنه مثنّى، وكسرة النون ليست علامة النصب.",
                          "This dual verbal noun gives the number of occurrences. Yāʾ marks the accusative. The final kasra belongs to the nūn.")
            } else {
                guard bare(source) + (feminine ? "" : "ا") == noun else { return nil }
                let onAlif = !feminine && words[index].last?.unicodeScalars.contains("ً") == true
                form = source + (feminine ? "ً" : onAlif ? "اً" : "ًا")
                if let adjective {
                    guard feminine == adjective.hasSuffix("ةً") else { return nil }
                    reason = ("وُصف المصدر لبيان النوع الذي وقع عليه الفعل، ونصبه فعله.",
                              "The modified verbal noun describes how the action took place. The verb assigns its accusative case.")
                } else {
                    reason = ("نُصب المصدر بفعله لتوكيد وقوع الحدث.", "The verb governs this verbal noun, which emphasizes the action.")
                }
            }
        }
        guard let matched = fit(words[index], form) else { return nil }
        let carrier = counted || bare(form).hasSuffix("ا") ? noun.count-2 : noun.count-1
        var sourceWord = item(matched, ("مصدر", "Verbal noun"), role, ("منصوب", "Accusative"),
                              counted ? ("الياء", "Yāʾ") : fatha, reason, head: 0, carrier: carrier,
                              root: motive == nil ? action.root : nil, pattern: motive == nil && !counted ? action.sourcePattern : nil,
                              uncertain: motive != nil)
        sourceWord.illustrationIDs = [motive != nil ? "17:31" : counted ? "69:14" : adjective != nil ? "48:1" : "4:164"]
        let possibilities = attached ? ["تُ", "تَ", "تِ"] : [""]
        let readings = possibilities.compactMap { suffix -> String? in
            let stem = attached ? String(action.past.unicodeScalars.dropLast()) + "ْ" : (feminineTa ? ta : action.past)
            return fit(words[0], stem + suffix)
        }
        guard let reading = readings.first else { return nil }
        let explanation = attached
            ? ("بُني على السكون لاتصاله بتاء الفاعل، والتاء ضمير في محل رفع فاعل.",
               "The past verb has sukūn before the subject suffix. The final vowel belongs to the pronoun.")
            : ("فعل ماضٍ مبني على الفتح، يتلوه فاعله أو ما وقع عليه الفعل.",
               "A past verb built on fatha with a following subject or object.")
        var verb = item(reading, past, past, fixed, attached ? ("السكون", "Sukūn") : ("الفتح", "Fatha"),
                        explanation, carrier: key.count-1, root: action.root, pattern: action.pattern,
                        uncertain: readings.count > 1)
        if hasTa { verb.cuts = [key.count] }
        if feminineTa {
            verb.reason = "تاء التأنيث الساكنة علامة على تأنيث الفاعل المذكور بعدها."
            verb.reasonEN = "Feminine tāʾ marks agreement with the following subject."
            if reading.last?.unicodeScalars.contains("ِ") == true {
                verb.reason += " كُسرت التاء في الوصل لالتقاء الساكنين."
                verb.reasonEN += " Its kasra links to the next word."
            }
        }
        verb.alternatives = Array(readings.dropFirst())
        var result = [verb]
        if arguments > 0 {
            func nominal(_ offset: Int, _ actor: Bool) -> Decision? {
                ArabicGrammar.clauseNoun(words[offset], prior: prior[offset], state: actor ? .nominative : .accusative,
                                         role: actor ? subject : object, head: 0, reason: actor ? subjectReason : objectReason)
            }
            if arguments == 2 {
                var pairs = [[Decision]]()
                // Prefer a sentient agent to an inanimate object. Keep
                // personification possible when the writer marks the case.
                let reverse = inanimate.contains(stem(names[1])) && intentional.contains(stem(names[2]))
                for actorFirst in reverse ? [false, true] : [true, false] {
                    if feminineTa && !female.contains(stem(names[actorFirst ? 1 : 2])) { continue }
                    guard let first = nominal(1, actorFirst), let second = nominal(2, !actorFirst) else { continue }
                    pairs.append([first, second])
                }
                guard let pair = ranked(pairs) else { return nil }
                for var argument in pair {
                    if reverse && argument.uncertain {
                        argument.reason += " رُجّح هذا الترتيب لدلالة الاسمين، ويجوز أن يراد وجه آخر."
                        argument.reasonEN += " The meanings favor this order, but the reverse reading is possible."
                    }
                    result.append(argument)
                }
            } else {
                guard let only = nominal(1, !attached) else { return nil }
                result.append(only)
            }
        }
        result.append(sourceWord)
        if let adjective {
            guard let modifier = fit(words[last], adjective) else { return nil }
            result.append(item(modifier, ("صفة", "Adjective"), ("نعت", "Modifier"), ("منصوب", "Accusative"), fatha,
                               ("تبع المصدر المنعوت في النصب والتنكير.", "The modifier follows the indefinite verbal noun in the accusative."),
                               head: index, carrier: adjective.count - (feminine ? 1 : 2)))
        } else if prep {
            guard let dependent = ArabicGrammar.clauseNoun(words[last], prior: prior[last], state: .genitive,
                role: ("اسم مجرور", "Object of a preposition"), head: nil,
                reason: ("جرّت اللام الاسم، ويتعلّق الجار والمجرور بالمصدر في هذا الوجه.",
                         "The attached lām assigns genitive case. The phrase complements the proposed motive."), prefixed: true)
            else { return nil }
            result.append(dependent)
        }
        return result
    }
}
