import Foundation

/// Compare connected constructions. A punctuation cue ranks the
/// readings but cannot invalidate an explicit vowel on either governed word.
enum ArabicConstruction {
    private typealias Decision = ArabicGrammar.Decision
    private enum Reading { case exclamation, question, negation }
    private static let forms: Set<String> = [
        "أحسن", "أجمل", "أعظم", "أكرم", "أوسع", "أسرع", "أصغر", "أكبر", "أطول",
        "أقصر", "أصدق", "أعدل", "أعلم", "أفصح", "أبلغ", "أقرب", "أبعد", "أكمل",
        "أشرف", "أطيب", "أحكم", "أجود", "أصعب", "أسهل", "أحلم", "أجدر", "أنفع",
        "أكثر", "أسعد", "أيسر", "أرفع", "أحلى", "أبهى", "أعلى", "أصفى", "أقوى"
    ]

    static func analyze(_ words: [String], prior: [ArabicGrammar.Decision],
                        delimiter: String) -> [ArabicGrammar.Decision]? {
        guard words.count >= 2, words.count == prior.count else { return nil }
        let initial = String(words[0].unicodeScalars.filter { !EngineGlyph.isMark($0) })
        if let clause = ArabicClause.analyze(words, prior: prior, initial: initial) { return clause }
        if initial == "إذا" { return ArabicGrammar.conditionalWithOvertSubject(words, prior: prior) }
        if initial == "إن" { return ArabicGrammar.predicateWithLam(words, prior: prior) }
        if initial == "كفى" || initial == "وكفى" { return ArabicGrammar.sufficientWithBa(words, prior: prior) }
        if words.count == 2 {
            if initial.hasPrefix("إيا") { return ArabicGrammar.independentObject(words, prior: prior) }
            if let resumed = ArabicGrammar.resumedObject(words, prior: prior) { return resumed }
        }
        guard ["ما", "كم", "نعم", "بئس", "حبذا"].contains(initial)
                || (words.count == 2 && forms.contains(initial)) else { return nil }
        let cues = delimiter.prefix { !$0.isNewline && ("!؟? ".contains($0) || $0 == "\t") }
        let asking = cues.contains("?") || cues.contains("؟")
        let emphatic = cues.contains("!")
        if initial == "ما", !asking, words.count >= 3,
           !forms.contains(String(words[1].unicodeScalars.filter { !EngineGlyph.isMark($0) })),
           let negative = ArabicGrammar.negativePredicate(words, prior: prior) { return negative }
        if initial == "كم" {
            return count(words, prior: prior, asking: asking, emphatic: emphatic)
        }
        if words.count == 2, forms.contains(initial) {
            return wonderWithBa(initial, words: words, prior: prior, emphatic: emphatic && !asking)
        }
        if initial == "ما" {
            if words.count == 2, let pronoun = wonderWithPronoun(words: words, asking: asking, emphatic: emphatic) {
                return pronoun
            }
            if !forms.contains(String(words[1].unicodeScalars.filter { !EngineGlyph.isMark($0) })),
               let reading = ArabicGrammar.interrogativeOrNegative(words, prior: prior, asking: asking) {
                return reading
            }
        }
        if initial != "ما" {
            return evaluation(initial, words: words, prior: prior)
        }
        guard words.count == 3 else { return nil }
        let bare = words.map { String($0.unicodeScalars.filter { !EngineGlyph.isMark($0) }) }
        let stem = bare[1]
        guard forms.contains(stem), stem.count == 4, !["الذي", "التي", "الذين", "اللذان", "اللتان"].contains(bare[2])
        else { return nil }
        let letters = Array(stem)
        let form = "أَ" + String(letters[1]) + "ْ" + String(letters[2]) + "َ" + String(letters[3])
        var order: [Reading] = asking && !emphatic ? [.question, .exclamation] : [.exclamation, .question]
        if ["أحسن", "أكرم", "أسرع", "أعلم", "أحكم", "أكمل", "أفصح", "أبلغ", "أسعد"].contains(stem) {
            order.append(.negation)
        }

        func realize(_ mode: Reading) -> (Reading, [String], Decision)? {
            let state: ArabicCase
            let role: (String, String)
            let reason: (String, String)
            switch mode {
            case .exclamation:
                state = .accusative
                role = ("مفعول به", "Direct object")
                reason = ("المتعجَّب منه مفعول به لفعل التعجّب.", "The object of wonder is the direct object of the exclamatory verb.")
            case .question:
                state = .genitive
                role = ("مضاف إليه", "Genitive complement")
                reason = ("أُضيف إليه اسم التفضيل فجُرّ.", "The elative governs this genitive complement.")
            case .negation:
                state = .nominative
                role = ("فاعل", "Subject")
                reason = ("أُسند إليه الفعل المنفي.", "The subject of the negated verb is nominative.")
            }
            let ending = stem.last == "ى" ? "" : (mode == .question ? "ُ" : "َ")
            guard let first = ArabicMarks.merge(words[0], "مَا", carrier: nil),
                  let predicate = ArabicMarks.merge(words[1], form + ending, carrier: nil),
                  let noun = ArabicGrammar.complement(words[2], prior: prior[2], state: state, role: role,
                        governor: 1, reason: reason, definite: true) else { return nil }
            return (mode, [first.full, predicate.full, noun.reading], noun)
        }
        let readings = order.compactMap(realize)
        guard let (mode, result, noun) = readings.first else {
            // Fail closed only within a recognized frame with incompatible
            // marks. An unsupported gap or complement retains normal analysis.
            guard words.contains(where: { $0.unicodeScalars.contains(where: EngineGlyph.isMark) }),
                  bare[2].hasPrefix("ال") || prior[2].pos == "اسم علم" else { return nil }
            return zip(words, prior).map { word, old in
                var d = old
                d.uncertain = true
                d.linkedReading = true
                d.reading = word
                d.governor = nil
                d.carrier = nil
                d.role = "غير محسوم"
                d.roleEN = "Unresolved"
                d.sign = d.role
                d.signEN = d.roleEN
                d.state = d.role
                d.stateEN = d.roleEN
                d.reason = "لم تتوافق الحركات مع أوجه التعجّب أو السؤال أو النفي المدعومة. حُفظ النص كما كُتب."
                d.reasonEN = "The supplied marks do not fit the supported exclamation, question or negation. Your text was preserved."
                d.alternatives = []
                return d
            }
        }
        let possible = readings.count > 1
        let cueContradiction = (asking != emphatic) && (asking ? mode != .question : mode != .exclamation)
        let review = (possible && asking == emphatic) || cueContradiction
        typealias Pair = (String, String)
        let fixed = ("مبني", "Indeclinable")
        let nominative = ("مرفوع", "Nominative")
        let nounPOS = ("اسم", "Noun")
        let past = ("فعل ماضٍ", "Past verb")
        let damma = ("الضمة", "Damma")
        let fatha = ("الفتحة", "Fatha")
        let still = ("السكون", "Sukun")
        func make(_ index: Int, _ pos: Pair, _ role: Pair, _ state: Pair, _ sign: Pair,
                  _ governor: Int?, _ explanation: Pair) -> Decision {
            let alternatives = readings.dropFirst().reduce(into: [String]()) { values, row in
                let value = row.1[index]
                if value != result[index] && !values.contains(value) { values.append(value) }
            }
            var d = Decision(reading: result[index], role: role.0, roleEN: role.1,
                             state: state.0, stateEN: state.1, sign: sign.0, signEN: sign.1,
                             reason: explanation.0, reasonEN: explanation.1,
                             governor: governor, carrier: index == 0 ? nil : bare[index].count - 1,
                             root: nil, pattern: nil, pos: pos.0, posEN: pos.1,
                             alternatives: alternatives, uncertain: review)
            if index == 1 {
                d.pattern = mode == .question ? "أَفْعَلُ" : "أَفْعَلَ"
                if stem.last == "ى" {
                    d.carrier = nil
                    d.sign = mode == .question ? "الضمة المقدرة" : "الفتح المقدر"
                    d.signEN = mode == .question ? "Estimated damma" : "Estimated fatha"
                }
            }
            d.linkedReading = true
            return d
        }

        var argument = noun
        argument.uncertain = argument.uncertain || review
        for (_, _, option) in readings.dropFirst() where option.reading != noun.reading {
            if !argument.alternatives.contains(option.reading) { argument.alternatives.append(option.reading) }
        }
        switch mode {
        case .exclamation:
            return [
                make(0, nounPOS, ("ما التعجبية", "Exclamatory mā"), ("في محل رفع مبتدأ", "In topic position"),
                     still, nil, ("نكرة تامة بمعنى شيء، والجملة الفعلية بعدها خبرها.",
                                  "An indefinite pronoun. The following verbal clause is its predicate.")),
                make(1, past, ("فعل التعجب", "Exclamatory verb"), fixed, fatha, nil,
                     ("فعل جامد على وزن أَفْعَلَ، وفاعله ضمير مستتر يعود على ما.",
                      "A fixed verb on the afʿala pattern. Its implied subject refers to mā.")),
                argument
            ]
        case .question:
            return [
                make(0, nounPOS, ("اسم استفهام", "Interrogative pronoun"), ("في محل رفع خبر مقدم", "Fronted predicate"),
                     still, nil, ("يسأل المتكلم عن تعيين الأفضل في صفة ما.",
                                  "The speaker asks which thing has the quality to the greatest degree.")),
                make(1, nounPOS, ("مبتدأ مؤخر", "Delayed topic"), nominative, damma, nil,
                     ("اسم تفضيل مرفوع وهو مضاف، وليس فعل التعجّب.",
                      "The elative is a nominative noun heading a possessive construction.")),
                argument
            ]
        case .negation:
            return [
                make(0, ("حرف", "Particle"), ("ما النافية", "Negative mā"),
                     ("لا محل له من الإعراب", "No syntactic case"), still, nil,
                     ("تنفي وقوع الفعل الماضي.", "Negates the past event.")),
                make(1, past, ("فعل ماضٍ", "Past verb"), fixed, fatha, nil,
                     ("رُجّحت قراءة الماضي المنفي لرفع الاسم بعده.", "A nominative subject supports the negated past-tense reading.")),
                argument
            ]
        }
    }

    /// In أَفْعِلْ به the imperative shape alone is not enough. Verify
    /// an actual attached bāʾ, its host and the compatible supplied marks.
    private static func wonderWithBa(_ key: String, words: [String], prior: [Decision],
                                     emphatic: Bool) -> [Decision]? {
        let letters = Array(key)
        guard letters.count == 4, !key.hasSuffix("ى"), letters[2] != "و", letters[2] != "ي",
              let subject = ArabicGrammar.exclamatorySubject(words[1], prior: prior[1]) else { return nil }
        let verb = "أَ" + String(letters[1]) + "ْ" + String(letters[2]) + "ِ" + String(letters[3]) + "ْ"
        guard let reading = ArabicMarks.merge(words[0], verb, carrier: nil) else { return nil }
        let review = !emphatic && !words[0].unicodeScalars.contains("ْ")
        let predicate = Decision(reading: reading.full, role: "فعل التعجب", roleEN: "Exclamatory verb",
            state: "مبني", stateEN: "Indeclinable", sign: "فتح مقدّر", signEN: "Estimated fatha",
            reason: "فعل ماض جامد جاء على صورة الأمر للتعجّب. يُسند إلى ما بعد الباء.",
            reasonEN: "A fixed verb in imperative form expresses wonder. Its subject follows bāʾ.",
            governor: nil, carrier: 3, root: nil, pattern: "أَفْعِلْ", pos: "فعل ماضٍ", posEN: "Past verb",
            alternatives: [], uncertain: review, linkedReading: true)
        var argument = subject
        argument.uncertain = argument.uncertain || review
        return [predicate, argument]
    }

    /// A suffix can be the exclamation's object or the elative's genitive
    /// complement. The governing vowel is on the stem in either reading.
    private static func wonderWithPronoun(words: [String], asking: Bool, emphatic: Bool) -> [Decision]? {
        let letters = Array(words[1].unicodeScalars.filter { !EngineGlyph.isMark($0) })
        guard letters.count > 4, letters[3] != "ى",
              forms.contains(String(String.UnicodeScalarView(letters.prefix(4)))),
              let first = ArabicMarks.merge(words[0], "مَا", carrier: nil) else { return nil }
        let key = String(String.UnicodeScalarView(letters.dropFirst(4)))
        let endings = ["ه": "هُ", "ها": "هَا", "هما": "هُمَا", "هم": "هُمْ", "هن": "هُنَّ",
                       "نا": "نَا", "كما": "كُمَا", "كم": "كُمْ", "كن": "كُنَّ", "ك": "كَ"]
        guard var suffix = endings[key] else { return nil }
        if key == "ك", words[1].unicodeScalars.last == "ِ" { suffix = "كِ" }
        let stem = "أَ" + String(letters[1]) + "ْ" + String(letters[2]) + "َ" + String(letters[3])
        let modes = asking && !emphatic ? [true, false] : [false, true]
        let readings = modes.compactMap { question in
            ArabicMarks.merge(words[1], stem + (question ? "ُ" : "َ") + suffix, carrier: 3)
                .map { (question, $0.full) }
        }
        guard let (question, form) = readings.first else { return nil }
        let review = (readings.count > 1 && asking == emphatic) || (asking != emphatic && question != asking)
        let ma = Decision(reading: first.full, role: question ? "اسم استفهام" : "ما التعجبية",
            roleEN: question ? "Interrogative pronoun" : "Exclamatory mā",
            state: question ? "في محل رفع خبر مقدم" : "في محل رفع مبتدأ",
            stateEN: question ? "Fronted predicate" : "In topic position", sign: "السكون", signEN: "Sukun",
            reason: question ? "سؤال عن التعيين." : "نكرة تامة، والجملة بعدها خبرها.",
            reasonEN: question ? "Asks which one." : "An indefinite pronoun followed by its predicate.",
            governor: nil, carrier: nil, root: nil, pattern: nil, pos: "اسم", posEN: "Noun",
            alternatives: [], uncertain: review, linkedReading: true)
        let host = Decision(reading: form, role: question ? "مبتدأ مؤخر" : "فعل التعجب",
            roleEN: question ? "Delayed topic" : "Exclamatory verb",
            state: question ? "مرفوع" : "مبني", stateEN: question ? "Nominative" : "Indeclinable",
            sign: question ? "الضمة" : "الفتحة", signEN: question ? "Damma" : "Fatha",
            reason: question ? "اسم تفضيل مضاف، والضمير في محل جرّ بالإضافة."
                             : "فعل تعجّب فاعله مستتر، والضمير المتصل في محل نصب مفعول به.",
            reasonEN: question ? "The elative governs an attached genitive pronoun."
                               : "The exclamatory verb has an implied subject. The attached pronoun is its object.",
            governor: nil, carrier: 3, root: nil, pattern: question ? "أَفْعَلُ" : "أَفْعَلَ",
            pos: question ? "اسم" : "فعل ماضٍ", posEN: question ? "Noun" : "Past verb",
            alternatives: readings.dropFirst().map { $0.1 }, uncertain: review, cuts: [4], linkedReading: true)
        return [ma, host]
    }

    /// A numeral question normally takes an accusative singular. An
    /// exclamation of abundance admits a genitive singular or plural.
    private static func count(_ words: [String], prior: [Decision], asking: Bool,
                              emphatic: Bool) -> [Decision]? {
        let key = String(words[1].unicodeScalars.filter { !EngineGlyph.isMark($0) })
        guard !key.hasPrefix("ال"), key != "من", key != "في",
              let particle = ArabicMarks.merge(words[0], "كَمْ", carrier: nil) else { return nil }
        let plural = key.hasSuffix("ات") || key.hasSuffix("ين")
            || ["رجال", "كتب", "أيام", "أشهر", "أعوام", "نجوم", "أطفال", "طلاب"].contains(key)
        let modes = (emphatic && !asking) || plural ? [false, true] : [true, false]
        let forms = modes.compactMap { question -> (Bool, Decision)? in
            guard !question || !plural else { return nil }
            let reason = question
                ? ("تمييز كم الاستفهامية مفرد منصوب عند تجردها من حرف الجر.",
                   "The singular specification of interrogative kam takes the accusative here.")
                : ("تمييز كم الخبرية مجرور، والدلالة على التكثير.",
                   "The genitive after declarative kam denotes abundance.")
            return ArabicGrammar.complement(words[1], prior: prior[1], state: question ? .accusative : .genitive,
                       role: ("تمييز", "Specification"), governor: 0, reason: reason, definite: false)
                .map { (question, $0) }
        }
        guard let (question, complement) = forms.first else { return nil }
        let conflict = asking != emphatic && asking != question
        let review = conflict || (asking == emphatic && forms.count > 1)
        var result = prior
        result[0] = Decision(reading: particle.full, role: question ? "اسم استفهام" : "كم الخبرية",
                             roleEN: question ? "Interrogative pronoun" : "Declarative kam",
                             state: "مبني", stateEN: "Indeclinable", sign: "السكون", signEN: "Sukun",
                             reason: question ? "سؤال عن عدد مجهول." : "إخبار عن كثرة العدد.",
                             reasonEN: question ? "Asks for a number." : "Expresses a large number.",
                             governor: nil, carrier: nil, root: nil, pattern: nil, pos: "اسم", posEN: "Noun",
                             alternatives: [], uncertain: review, linkedReading: true)
        result[1] = complement
        result[1].uncertain = complement.uncertain || review
        result[1].alternatives = forms.dropFirst().map { $0.1.reading }.filter { $0 != complement.reading }
        return result
    }

    private static func evaluation(_ initial: String, words: [String], prior: [Decision]) -> [Decision]? {
        let fused = initial == "حبذا"
        let praise = initial != "بئس"
        let form = fused ? "حَبَّذَا" : praise ? "نِعْمَ" : "بِئْسَ"
        guard words.count == (fused ? 2 : 3),
              let first = ArabicMarks.merge(words[0], form, carrier: nil),
              let raw = words.last, let baseline = prior.last,
              let singled = ArabicGrammar.complement(raw, prior: baseline, state: .nominative,
                  role: praise ? ("المخصوص بالمدح", "Object of praise") : ("المخصوص بالذم", "Object of blame"),
                  governor: nil, reason: ("على وجهٍ هو مبتدأ مؤخر، والجملة قبله خبر مقدّم.",
                    "On one analysis this is a delayed topic. The preceding clause supplies its predicate."),
                  definite: true) else { return nil }
        var result = [Decision(reading: first.full, role: praise ? "أسلوب مدح" : "أسلوب ذم",
                        roleEN: praise ? "Praise" : "Blame", state: "مبني", stateEN: "Indeclinable",
                        sign: "الفتح", signEN: "Fatha",
                        reason: fused ? "حبّ فعل ماض جامد للمدح وذا اسم إشارة فاعله." : "فعل ماض جامد يُنشأ به المدح أو الذم.",
                        reasonEN: fused ? "The fixed verb ḥabba expresses praise. Dhā is its subject." :
                            "A fixed past-tense verb expressing praise or blame.",
                        governor: nil, carrier: fused ? 1 : 2, root: nil, pattern: nil,
                        pos: fused ? "فعل واسم إشارة" : "فعل ماضٍ",
                        posEN: fused ? "Verb and demonstrative" : "Past verb",
                        alternatives: [], uncertain: false, cuts: fused ? [2] : [], linkedReading: true)]
        if !fused {
            let key = String(words[1].unicodeScalars.filter { !EngineGlyph.isMark($0) })
            guard key.hasPrefix("ال"), key.count > 3,
                  let agent = ArabicGrammar.complement(words[1], prior: prior[1], state: .nominative,
                    role: ("فاعل", "Subject"), governor: 0, reason: ("فاعل فعل المدح أو الذم معرّف بأل.",
                        "The subject of the evaluative verb carries the definite article."),
                    definite: true, lexical: key == "الخلق" ? "الْخُلُقُ" : nil) else { return nil }
            result.append(agent)
        }
        result.append(singled)
        return result
    }
}
