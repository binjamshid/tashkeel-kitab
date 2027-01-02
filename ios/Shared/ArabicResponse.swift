import Foundation

extension ArabicClause {
    private static let conditionalReplies: [String: String] = {
        let forms = ["هَلَكَ", "جَفَّ", "ظَهَرَ", "مَاتَ", "سَقَطَ", "فَسَدَ", "ضَاعَ", "غَرِقَ",
                     "تَأَخَّرَ", "فَشِلَ", "اِنْقَطَعَ", "رَحَلَ", "ضَعُفَ", "غَابَ", "نَجَحَ", "حَضَرَ"]
        return Dictionary(uniqueKeysWithValues: forms.map { ("ل" + bare($0), "لَ" + $0) })
    }()

    private static let hortative: [String: Bool] = [
        "تَسْتَغْفِر": true, "تَجْتَهِد": false, "تُسَاعِد": true, "تَقْرَأ": true,
        "تُكْرِم": true, "تَصْبِر": false, "تُسَافِر": false, "تَحْفَظ": true,
        "تَتَعَلَّم": true, "تَنْصُر": true, "تَعْمَل": false
    ]

    private static let imperfect = ("فعل مضارع", "Imperfect verb")
    private static let indicative = ("مرفوع", "Indicative")
    private static let retained = ("ثبوت النون", "Retention of nūn")
    private static let deleted = ("حذف النون", "Deletion of nūn")
    private static let damma = ("الضمة الظاهرة", "Visible damma")
    private static let sukun = ("السكون", "Sukūn")

    /// لولا before a nominal condition has a reply. Before an imperfect it
    /// can urge or invite. Neither use makes the next verb jussive.
    static func lawla(_ words: [String], prior: [Decision]) -> [Decision]? {
        guard let particle = fit(words[0], "لَوْلَا") else { return nil }
        func lead(_ role: Label, _ reason: Label, review: Bool = false) -> Decision {
            item(particle, ("حرف", "Particle"), role, ("لا محل له", "No case position"),
                 ("لا علامة", "No inflection"), reason, uncertain: review)
        }
        if words.count == 4 {
            guard let form = conditionalReplies[bare(words[2])], let verb = fit(words[2], form),
                  let topic = ArabicGrammar.clauseNoun(words[1], prior: prior[1], state: .nominative,
                    role: ("مبتدأ", "Topic"), head: nil,
                    reason: ("مبتدأ بعد لولا، وخبره محذوف لدلالته على الوجود العام.",
                             "The noun is a topic. Its omitted predicate expresses existence.")),
                  let agent = ArabicGrammar.clauseNoun(words[3], prior: prior[3], state: .nominative,
                    role: subject, head: 2, reason: subjectReason)
            else { return nil }
            var condition = lead(("حرف امتناع لوجود", "Counterfactual condition"),
                ("دلّت لولا على امتناع الجواب لوجود ما بعدها، وهي لا تجزم.",
                 "What follows lawlā prevents the result expressed in the reply. It does not assign jussive mood."))
            condition.illustrationIDs = ["2:251", "22:40"]
            var reply = item(verb, past, past, fixed, ("الفتح", "Fatha"),
                ("اللام واقعة في جواب لولا. دخلت على فعل ماضٍ فلا تجرّ ما بعده.",
                 "The lām introduces the answer to lawlā. It precedes a past verb and does not assign genitive case."),
                carrier: verb.count-1)
            reply.illustrationIDs = condition.illustrationIDs
            reply.cuts = [1]
            return [condition, topic, reply, agent]
        }
        guard words.count <= 3 else { return nil }
        let following = bare(words[1])
        for (stem, transitive) in hortative where words.count == 2 || transitive {
            for person in Person.allCases {
                let proposed = person.endingOfReading(stem, imperative: false)
                guard bare(proposed) == following, let form = fit(words[1], proposed) else { continue }
                var invitation = lead(("حرف تحضيض أو عرض", "Urging or invitation"),
                    ("دخلت لولا على المضارع. يحتمل الطلب الحثَّ أو العرض برفق، وتعيّنه النبرة والمقام.",
                     "With an imperfect, lawlā may urge or gently invite. Tone and context decide."), review: true)
                invitation.illustrationIDs = ["27:46"]
                var action = item(form, imperfect, imperfect, indicative, person == .singular ? damma : retained,
                    ("لا تنصب لولا المضارع ولا تجزمه، فبقي مرفوعًا.",
                     "The verb remains indicative after this use of lawlā."), carrier: form.count-1)
                if person != .singular && !form.contains("آ") { action.cuts = [stem.count] }
                var result = [invitation, action]
                if words.count == 3 {
                    guard let patient = ArabicGrammar.clauseNoun(words[2], prior: prior[2], state: .accusative,
                            role: object, head: 1, reason: objectReason) else { return nil }
                    result.append(patient)
                }
                return result
            }
        }
        // Reproach and a polite request phrased in the past can coincide.
        guard words.count == 2 else { return nil }
        for stem in ["اِجْتَهَدْ", "صَبَرْ", "سَاعَدْ", "قَرَأْ", "عَمِلْ", "سَافَرْ", "تَعَلَّمْ"] {
            for ending in ["تَ", "تِ"] where words[1].last == ending.last {
                guard let form = fit(words[1], stem + ending) else { continue }
                let rebuke = lead(("حرف توبيخ", "Possible reproach"),
                    ("إن كان العتاب على ما فات فهي للتوبيخ. وقد يراد طلب فعلٍ مستقبل بصيغة الماضي.",
                     "It can reproach a past omission. A request phrased in the past is also possible."), review: true)
                var verb = item(form, past, past, fixed, sukun,
                    ("تاء المخاطب ضمير في محل رفع فاعل.", "The second-person suffix is the subject."),
                    carrier: stem.count-1)
                verb.cuts = [stem.count]
                return [rebuke, verb]
            }
        }
        return nil
    }

    /// Only license a request reading when an intended consequence makes
    /// semantic sense. The next imperfect, by itself, is insufficient.
    private struct Request {
        let imperative: String
        let objects: Set<String>
        let outcomes: [String]
        var needsObject = false
        var weak = false
    }

    private static let requests = [
        Request(imperative: "اِجْتَهِد", objects: [], outcomes: ["تَنْجَح", "تُفْلِح", "تَفُوز", "تَتَفَوَّق"]),
        Request(imperative: "اِصْبِر", objects: [], outcomes: ["تَظْفَر", "تَنْجَح", "تَسْلَم", "تُفْلِح"]),
        Request(imperative: "اِقْرَأ", objects: ["الكتاب", "النص", "الدرس", "القصة", "القصيدة"],
                outcomes: ["تَفْهَم", "تَتَعَلَّم", "تَعْلَم", "تَسْتَفِيد"]),
        Request(imperative: "اِحْفَظ", objects: ["الدرس", "القصيدة", "الكتاب", "النص"],
                outcomes: ["تَنْجَح", "تَتَفَوَّق"]),
        Request(imperative: "اِتَّقِ", objects: ["الله"], outcomes: ["تُفْلِح", "تَنْجَح", "تَسْلَم"],
                needsObject: true, weak: true),
        Request(imperative: "اِعْمَل", objects: [], outcomes: ["تَنْجَح", "تَكْسِب", "تَرْبَح", "تُفْلِح"]),
        Request(imperative: "اُدْرُس", objects: ["الدرس", "الكتاب"], outcomes: ["تَنْجَح", "تَفْهَم", "تَتَفَوَّق"])
    ]

    private enum Person: CaseIterable {
        case singular, dual, plural, feminine
        var commandSuffix: String {
            switch self {
            case .singular: return "ْ"
            case .dual: return "َا"
            case .plural: return "ُوا"
            case .feminine: return "ِي"
            }
        }
        // The written seat changes before a pronominal ending. In the
        // dual a single maddah carries both the hamza and the long vowel.
        func endingOfReading(_ stem: String, imperative: Bool) -> String {
            if stem == "اِقْرَأ" || stem == "تَقْرَأ" {
                let base = String(stem.dropLast())
                switch self {
                case .dual: return base + (imperative ? "آ" : "آنِ")
                case .plural: return base + (imperative ? "ؤُوا" : "ؤُونَ")
                case .feminine: return base + (imperative ? "ئِي" : "ئِينَ")
                case .singular: break
                }
            }
            return stem + (imperative ? commandSuffix : indicativeSuffix)
        }

        var indicativeSuffix: String {
            switch self {
            case .singular: return "ُ"
            case .dual: return "َانِ"
            case .plural: return "ُونَ"
            case .feminine: return "ِينَ"
            }
        }
    }

    private struct Inflected {
        let context: Request
        let person: Person
    }

    private static let imperatives: [String: Inflected] = {
        var result = [String: Inflected]()
        for request in requests {
            for person in Person.allCases where person == .singular || !request.weak {
                let key = bare(request.weak ? request.imperative : person.endingOfReading(request.imperative, imperative: true))
                result[key] = Inflected(context: request, person: person)
            }
        }
        return result
    }()

    static func request(_ words: [String], prior: [Decision], initial: String) -> [Decision]? {
        guard words.count <= 3, let entry = imperatives[initial] else { return nil }
        let rule = entry.context, person = entry.person
        let hasObject = words.count == 3
        guard hasObject ? rule.objects.contains(bare(words[1])) : !rule.needsObject else { return nil }
        let linked = hasObject && person == .singular && !rule.weak
            && words[0].last?.unicodeScalars.contains("ْ") != true
        let proposed = rule.weak ? rule.imperative : (linked ? rule.imperative + "ِ"
            : person.endingOfReading(rule.imperative, imperative: true))
        guard let action = fit(words[0], proposed) else { return nil }
        let actionSign = rule.weak ? ("حذف حرف العلة", "Deletion of a weak letter")
                                   : person == .singular ? sukun : deleted
        let actionReason = rule.weak
            ? ("حُذف حرف العلة من آخر فعل الأمر وبقيت الكسرة دليلا عليه.",
               "The imperative loses its final weak letter. The kasra indicates the omitted letter.")
            : person != .singular
                ? ("بُني الأمر على حذف النون لاتصاله بضمير من ضمائر الرفع.",
                   "The imperative lacks the nūn of the corresponding indicative form and has a subject suffix.")
                : linked
                    ? ("بُني الأمر على السكون، وحُرّك بالكسر في الوصل لالتقاء الساكنين.",
                       "The imperative takes sukūn and uses a linking kasra before the definite article.")
                    : ("أمر مبني على السكون وفاعله مستتر.", "An imperative with sukūn and an implied subject.")
        var first = item(action, ("فعل أمر", "Imperative"), ("فعل أمر", "Imperative"), fixed,
                         actionSign, actionReason, carrier: person == .singular && !rule.weak ? action.count-1 : nil)
        if person != .singular && !action.contains("آ") { first.cuts = [rule.imperative.count] }
        var result = [first]
        if hasObject {
            guard let direct = ArabicGrammar.clauseNoun(words[1], prior: prior[1], state: .accusative,
                    role: object, head: 0, reason: objectReason) else { return nil }
            result.append(direct)
        }
        let raw = words[words.count-1]
        let joined = bare(raw).hasPrefix("ف")
        let prefix = joined ? "فَ" : ""
        let regular = person == .singular
        let dependentEnding = regular ? (joined ? "َ" : "ْ") : person.commandSuffix
        for stem in rule.outcomes {
            var options = [[Decision]]()
            for independent in [false, true] {
                let ending = independent ? person.indicativeSuffix : dependentEnding
                let short = regular && !independent && !joined
                    ? ["تَفُوز": "تَفُز", "تَسْتَفِيد": "تَسْتَفِد"][stem] : nil
                guard let form = fit(raw, prefix + (short ?? stem) + ending) else { continue }
                let mood: Label = independent ? indicative : joined ? ("منصوب", "Subjunctive") : ("مجزوم", "Jussive")
                let sign: Label = regular ? (independent ? damma : joined ? fatha : sukun) : (independent ? retained : deleted)
                let reason: Label = independent
                    ? ("الرفع على الاستئناف، فتفيد الجملة خبرا مستقلا بعد الطلب.",
                       "The indicative begins a separate assertion after the request.")
                    : joined
                        ? ("نُصب المضارع بأن مضمرة بعد فاء السببية إذا أُريد أن الفعل نتيجة للطلب.",
                           "If this is the intended result of the request, an implicit ʾan after the causal fāʾ assigns the subjunctive.")
                        : ("جُزم في جواب الطلب على تقدير شرط، إذا أُريد ترتّب هذه النتيجة على امتثال الأمر.",
                           "As an intended consequence of complying with the request, it is jussive under an implied condition.")
                var verb = item(form, imperfect, imperfect, mood, sign, reason,
                                carrier: regular || independent ? form.count-1 : nil)
                if !independent { verb.illustrationIDs = joined ? ["20:81", "63:10"] : ["14:31"] }
                if short != nil {
                    verb.reason += " حُذفت عين الأجوف لالتقاء الساكنين، وعلامة الجزم السكون على آخره."
                    verb.reasonEN += " The hollow verb loses its medial vowel. Final sukūn is the jussive sign."
                }
                if joined { verb.cuts.append(1) }
                if !regular { verb.cuts.append(stem.count + prefix.count) }
                options.append([verb])
            }
            if let chosen = ranked(options) { return result + chosen }
        }
        return nil
    }
}
