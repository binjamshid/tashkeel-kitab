import Foundation

/// Compare complete parses of ما أفعل ... . A punctuation cue ranks the
/// readings but cannot invalidate an explicit vowel on either governed word.
enum ArabicConstruction {
    private typealias Decision = ArabicGrammar.Decision
    private enum Reading { case exclamation, question, negation }
    private static let forms: Set<String> = [
        "أحسن", "أجمل", "أعظم", "أكرم", "أوسع", "أسرع", "أصغر", "أكبر", "أطول",
        "أقصر", "أصدق", "أعدل", "أعلم", "أفصح", "أبلغ", "أقرب", "أبعد", "أكمل",
        "أشرف", "أطيب", "أحكم", "أجود", "أصعب", "أسهل", "أحلم", "أجدر", "أنفع"
    ]

    static func analyze(_ words: [String], prior: [ArabicGrammar.Decision],
                        delimiter: String) -> [ArabicGrammar.Decision]? {
        guard words.count == 3, prior.count == 3 else { return nil }
        let bare = words.map { String($0.unicodeScalars.filter { !EngineGlyph.isMark($0) }) }
        let stem = bare[1], noun = bare[2]
        // A simple definite declinable noun. Leave suffixes, weak finals,
        // dual/masculine plural signs and longer attachments to morphology.
        guard bare[0] == "ما", forms.contains(stem), noun.hasPrefix("ال"), noun.count > 3,
              let last = noun.last, !"اويى".contains(last),
              !noun.hasSuffix("ون"), !noun.hasSuffix("ين"), !noun.hasSuffix("ان"),
              noun != "الذين", noun != "اللذان",
              let units = ArabicMarks.units(prior[2].reading), units.count == noun.count
        else { return nil }
        let letters = Array(stem)
        let form = "أَ" + String(letters[1]) + "ْ" + String(letters[2]) + "َ" + String(letters[3])
        let nominal = units.enumerated().map { i, cluster in
            String(String.UnicodeScalarView(cluster.filter { i < units.count - 1 || !ArabicMarks.short($0) }))
        }.joined()
        let plural = noun.hasSuffix("ات") && !["الأصوات", "الأبيات", "الأوقات", "النبات", "الثبات"].contains(noun)
        let cues = delimiter.prefix { !$0.isNewline && ("!؟? ".contains($0) || $0 == "\t") }
        let asking = cues.contains("?") || cues.contains("؟")
        let emphatic = cues.contains("!")
        var order: [Reading] = asking && !emphatic ? [.question, .exclamation] : [.exclamation, .question]
        if ["أحسن", "أكرم", "أسرع", "أعلم", "أحكم", "أكمل", "أفصح", "أبلغ"].contains(stem) {
            order.append(.negation)
        }

        func realize(_ mode: Reading) -> [String]? {
            let object = plural ? "ِ" : "َ"
            let proposal = ["مَا", form + (mode == .question ? "ُ" : "َ"),
                            nominal + (mode == .question ? "ِ" : mode == .negation ? "ُ" : object)]
            let merged = zip(words, proposal).compactMap { ArabicMarks.merge($0, $1, carrier: nil)?.full }
            return merged.count == 3 ? merged : nil
        }
        let readings = order.compactMap { mode in realize(mode).map { (mode, $0) } }
        guard let (mode, result) = readings.first else {
            return zip(words, prior).map { word, old in
                var d = old
                d.uncertain = true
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
        let kasra = ("الكسرة", "Kasra")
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
            if index == 2 { d.cuts = prior[index].cuts }
            if index == 1 { d.pattern = mode == .question ? "أَفْعَلُ" : "أَفْعَلَ" }
            return d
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
                make(2, nounPOS, ("مفعول به", "Direct object"), ("منصوب", "Accusative"), plural ? kasra : fatha, 1,
                     plural ? ("وقع عليه فعل التعجب، ونُصب بالكسرة نيابة عن الفتحة لجمع المؤنث السالم.",
                               "The object of the exclamatory verb takes kasra as a sound feminine plural.")
                            : ("المتعجَّب منه مفعول به لفعل التعجب.",
                               "The object of wonder is the direct object of the exclamatory verb."))
            ]
        case .question:
            return [
                make(0, nounPOS, ("اسم استفهام", "Interrogative pronoun"), ("في محل رفع خبر مقدم", "Fronted predicate"),
                     still, nil, ("يسأل المتكلم عن تعيين الأفضل في صفة ما.",
                                  "The speaker asks which thing has the quality to the greatest degree.")),
                make(1, nounPOS, ("مبتدأ مؤخر", "Delayed topic"), nominative, damma, nil,
                     ("اسم تفضيل مرفوع وهو مضاف، وليس فعل التعجّب.",
                      "The elative is a nominative noun heading a possessive construction.")),
                make(2, nounPOS, ("مضاف إليه", "Genitive complement"), ("مجرور", "Genitive"), kasra, 1,
                     ("أُضيف إليه اسم التفضيل فجُرّ.", "The elative governs this genitive complement."))
            ]
        case .negation:
            return [
                make(0, ("حرف", "Particle"), ("ما النافية", "Negative mā"),
                     ("لا محل له من الإعراب", "No syntactic case"), still, nil,
                     ("تنفي وقوع الفعل الماضي.", "Negates the past event.")),
                make(1, past, ("فعل ماضٍ", "Past verb"), fixed, fatha, nil,
                     ("رُجّحت قراءة الماضي المنفي لرفع الاسم بعده.", "A nominative subject supports the negated past-tense reading.")),
                make(2, nounPOS, ("فاعل", "Subject"), nominative, damma, 1,
                     ("أُسند إليه الفعل المنفي.", "The subject of the negated verb is nominative."))
            ]
        }
    }
}
