import Accelerate
import Foundation

/// Optional morphological evidence, trained separately from vocalization.
/// Predicted dependency edges are proposals, not Arabic grammatical governors.
struct ArabicSyntax: Sendable {
    enum Part: Int, Sendable {
        case other, noun, adjective, name, number, perfect, imperfect, pronoun
        case adposition, determiner, particle, coordinating, subordinating, adverb
        var nominal: Bool { self == .noun || self == .adjective || self == .name || self == .number }
    }
    enum Link: Int, Sendable {
        case other, subject, deputy, object, adjective, dependent, oblique, coordinated
        case root, determiner, preposition, adverb
    }
    enum State: Int, Sendable {
        case other, nominative, accusative, genitive, indicative, subjunctive, jussive
        var label: (String, String) {
            switch self {
            case .nominative: return ("مرفوع", "Nominative")
            case .accusative: return ("منصوب", "Accusative")
            case .genitive: return ("مجرور", "Genitive")
            case .indicative: return ("مرفوع", "Indicative")
            case .subjunctive: return ("منصوب", "Subjunctive")
            case .jussive: return ("مجزوم", "Jussive")
            case .other: return ("غير محسوم", "Unresolved")
            }
        }
    }

    struct Hint: Sendable {
        let part: Part
        let link: Link
        let state: State
        let head: Int?
        let partScore, linkScore, stateScore, headScore: Float
        // Noun, adjective, name and numeral can compete while still
        // agreeing that the token belongs to the nominal paradigm.
        var nominalMass: Float = 0
        var classScore: Float { part.nominal ? max(partScore, nominalMass) : partScore }
    }

    static let byteCount = 2_455_228
    private let characters, vocabulary, output, bias: [Float]
    private let layers: [ArabicSentence.Layer]
    private static let codes = Dictionary(uniqueKeysWithValues: ArabicSentence.alphabet.enumerated().map { ($1, $0+1) })

    init?(url: URL?, expectedDigest: String) {
        guard let weights = ArabicSentence.load(url: url, expectedDigest: expectedDigest,
                                                byteCount: Self.byteCount, magic: "TKSYNT01") else { return nil }
        var cursor = 0
        func take(_ count: Int) -> [Float] {
            defer { cursor += count }
            return Array(weights[cursor..<(cursor+count)])
        }
        characters = take(37*8)
        vocabulary = take(16384*32)
        var recurrent = [ArabicSentence.Layer]()
        for k in 0..<4 {
            recurrent.append(.init(x: take((k < 2 ? 160 : 256)*512), recurrent: take(128*512), bias: take(512)))
        }
        layers = recurrent
        output = take(256*50)
        bias = take(50)
        guard cursor == weights.count else { return nil }
    }

    private func vector(_ text: String) -> [Float]? {
        let letters = text.unicodeScalars.filter { !EngineGlyph.isMark($0) }
        guard (1...32).contains(letters.count) else { return nil }
        var ids = [Int](), hash = 0
        for scalar in letters {
            guard let code = Self.codes[scalar] else { return nil }
            ids.append(code)
            hash = (hash * 37 + code) % 16383
        }
        var input = [Float]()
        for direction in [ids, Array(ids.reversed())] {
            for k in 0..<8 {
                let n = (k < direction.count ? direction[k] : 0)*8
                input.append(contentsOf: characters[n..<(n+8)])
            }
        }
        let start = (hash+1)*32
        input.append(contentsOf: vocabulary[start..<(start+32)])
        return input
    }

    func predict(_ words: [String]) -> [Hint?]? {
        var hints = [Hint?](repeating: nil, count: words.count)
        var start = 0
        while start < words.count {
            var end = start, inputs = [Float]()
            while end < min(words.count, start+32), let vector = vector(words[end]) {
                inputs.append(contentsOf: vector)
                end += 1
            }
            if end == start { start += 1; continue }
            inputs.append(contentsOf: repeatElement(0, count: (32-end+start)*160))
            for pair in 0..<2 {
                var out = [Float](repeating: 0, count: 32*256)
                for direction in 0...1 {
                    guard layers[2*pair + direction].run(input: inputs, width: 32,
                                                         reverse: direction == 1, output: &out) else { return nil }
                }
                inputs = out
            }
            var logits = [Float](repeating: 0, count: 32*50)
            cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, 32, 50, 256,
                        1, inputs, 256, output, 256, 0, &logits, 50)
            for i in start..<end {
                let base = 50*(i-start)
                func best(_ range: Range<Int>) -> (Int, Float) {
                    var index = range.lowerBound
                    for j in range where logits[base+j]+bias[j] > logits[base+index]+bias[index] { index = j }
                    let max = logits[base+index]+bias[index]
                    var total: Float = 0
                    for j in range { total += expf(logits[base+j]+bias[j]-max) }
                    return (index-range.lowerBound, 1/total)
                }
                let pos = best(0..<14), relation = best(14..<26), tag = best(26..<33), distance = best(33..<50)
                let head = distance.0 <= 8 ? i - distance.0 : i + (distance.0-8)
                guard let part = Part(rawValue: pos.0), let link = Link(rawValue: relation.0),
                      let state = State(rawValue: tag.0) else { return nil }
                let peak = logits[base + pos.0] + bias[pos.0]
                var nominal: Float = 0
                for j in 1...4 { nominal += expf(logits[base+j] + bias[j] - peak) * pos.1 }
                hints[i] = Hint(part: part, link: link, state: state,
                                head: head != i && (start..<end).contains(head) ? head : nil,
                                partScore: pos.1, linkScore: relation.1, stateScore: tag.1, headScore: distance.1,
                                nominalMass: min(nominal, 1))
            }
            start = end
        }
        return hints
    }
}

extension ArabicSyntax {
    /// A relation label cannot decide voice. Require a recognizable
    /// vowel pattern, and keep an unvocalized or weak stem unresolved.
    private static func passive(_ token: String, part: Part) -> Bool? {
        guard var word = ArabicMarks.units(token), word.count >= 3 else { return nil }
        func mark(_ letter: [Unicode.Scalar]) -> Unicode.Scalar? { letter.first(where: ArabicMarks.short) }
        if word.count >= 4, ["و", "ف"].contains(word[0][0]), mark(word[0]) == "َ",
           word.count > 4 || mark(word[1]) == "ُ" {
            word.removeFirst()
        }
        if part == .perfect, word.count > 3, word.last?.first == "ت",
           mark(word[word.count-2]) == "َ" { word.removeLast() }
        guard let first = mark(word[0]) else { return nil }
        let before = mark(word[word.count-2])
        if part == .perfect {
            if first == "ُ" && before == "ِ" { return true }
            if first == "َ" { return false }
        }
        if part == .imperfect {
            guard "أنيت".unicodeScalars.contains(word[0][0]) else { return nil }
            if first == "ُ" && before == "َ" { return true }
            if first == "َ" || (first == "ُ" && before == "ِ") { return false }
        }
        return nil
    }

    /// The case predicted for a noun is independent of the final printed
    /// vowel. Require the complete form of the suffix before assigning a
    /// letter sign, and do not invent a visible mark on a weak final.
    private struct Ending {
        let ar: String
        let en: String
        let carrier: Int?
        var explanation: (String, String)?

        init(_ ar: String, _ en: String, _ carrier: Int?, _ explanation: (String, String)? = nil) {
            self.ar = ar
            self.en = en
            self.carrier = carrier
            self.explanation = explanation
        }
    }

    static let lexicalNun: Set<String> = [
        "قانون", "شؤون", "زيتون", "ليمون", "مليون", "إنسان", "ميدان", "برهان", "حصان", "صين",
        "فلسطين", "تشرين", "حسين", "دين", "عين", "حين", "لبنان", "سودان", "إيران", "عمان", "يابان",
        "أردن", "إعلان", "بيان", "مكان", "سكان", "يقين", "ملايين", "مسكين", "سكين", "حنين",
        "تمرين", "تكوين", "تعاون", "تلفزيون", "برلمان", "لسان", "زمن", "ميزان", "عنوان", "تأمين",
        "حنان", "امتحان", "ديوان", "إحسان", "موازين", "قوانين", "شرايين", "عناوين"
    ]

    private static func ending(_ hint: Hint, key: String, stem: String, form: [[Unicode.Scalar]],
                               previous: String, next: String, article: Bool) -> Ending? {
        let end = form.count - 1
        let mood = hint.state
        let verb = hint.part == .imperfect
        func short(_ i: Int) -> Unicode.Scalar? { form[i].first(where: ArabicMarks.short) }
        let last = short(end)
        let before = short(end-1)
        let support = !verb && key.hasSuffix("ا") && before == "ً" && last == nil
        let pronounVerb = verb && (key.first == "ت" || key.first == "ي") && form.count >= 5
        let letterEnding = key.hasSuffix("ون") || key.hasSuffix("ين") || key.hasSuffix("ان")
        if letterEnding && (verb || !lexicalNun.contains(stem)) {
            guard form.count >= 4, !form[end].contains("ّ") else { return nil }
            let preceding = short(end-2)
            let dualAlif = key.hasSuffix("ان") && preceding == "َ" && before == nil && last == "ِ"
            let dualYa = key.hasSuffix("ين") && preceding == "َ" && before == "ْ" && last == "ِ"
            let pluralWaw = key.hasSuffix("ون") && preceding == "ُ" && before == nil && last == "َ"
            let pluralYa = key.hasSuffix("ين") && preceding == "ِ" && before == nil && last == "َ"
            if verb {
                guard pronounVerb, mood == .indicative,
                      dualAlif || pluralWaw || (pluralYa && key.first == "ت") else { return nil }
                return Ending("ثبوت النون", "Retention of nūn", end,
                              ("ثبوت النون علامة رفع الفعل من الأفعال الخمسة.",
                               "Retention of nūn marks the indicative in this verb form."))
            }
            // A proper name, such as عثمان, is not a dual just because it ends in ان.
            if hint.part == .name {
                guard mood == .genitive, last == "َ", !article, ArabicGrammar.knownDiptote(key) else { return nil }
            } else {
                let nominative = mood == .nominative
                guard nominative ? (dualAlif || pluralWaw) : (dualYa || pluralYa) else { return nil }
                let dual = dualAlif || dualYa
                let label = nominative ? (dual ? ("الألف", "Alif") : ("الواو", "Wāw")) : ("الياء", "Yāʾ")
                let why = dual
                    ? ("علامة المثنى هي الحرف قبل النون. وتُكسر النون في هذه القراءة.",
                       "The letter before nūn marks dual case. The nūn carries a kasra in this reading.")
                    : ("علامة الجمع هي الحرف قبل النون. وتُفتح النون في هذه القراءة.",
                       "The letter before nūn marks plural case. The nūn carries a fatḥa in this reading.")
                return Ending(label.0, label.1, end-1, why)
            }
        }
        if key.hasSuffix("وا") {
            guard pronounVerb, last == nil, before == nil, short(end-2) == "ُ",
                  (mood == .jussive && ["لم","لما"].contains(previous)) ||
                  (mood == .subjunctive && ["لن","كي","أن","حتى"].contains(previous)) else { return nil }
            return Ending("حذف النون", "Deletion of nūn", nil,
                          ("حُذفت نون الفعل وبقيت واو الجماعة والألف الفارقة.",
                           "The plural wāw and its following alif remain after the nūn is dropped."))
        }
        if last == nil && !form[end].contains("ّ") {
            let alif = key.hasSuffix("ى") && (before == "َ" || (!verb && before == "ً"))
            let ya = key.hasSuffix("ي") && before == "ِ"
            let waw = key.hasSuffix("و") && before == "ُ"
            if (verb && mood == .indicative && (alif || ya || waw))
                || (!verb && mood == .nominative && (alif || (ya && article))) {
                return Ending("الضمة المقدرة", "Estimated ḍamma", nil)
            }
            if alif && (mood == .accusative || mood == .subjunctive) {
                return Ending("الفتحة المقدرة", "Estimated fatḥa", nil)
            }
            if mood == .genitive && (alif || (ya && article)) {
                return Ending("الكسرة المقدرة", "Estimated kasra", nil)
            }
        }
        if key.hasSuffix("ى") || (key.hasSuffix("ا") && !support) { return nil }
        let plural = stem.hasSuffix("ات") && !ArabicGrammar.brokenPluralOrSingular(stem)
        switch mood {
        case .nominative where last == "ُ" || last == "ٌ", .indicative where last == "ُ":
            return Ending("الضمة الظاهرة", "Visible damma", end)
        case .accusative where plural && (last == "ِ" || last == "ٍ"):
            return Ending("الكسرة نيابة عن الفتحة", "Kasra in place of fatha", end)
        case .accusative where !plural && (last == "َ" || last == "ً" || support), .subjunctive where last == "َ":
            return Ending("الفتحة الظاهرة", "Visible fatha", support ? end-1 : end)
        case .genitive where last == "ِ" || last == "ٍ":
            return Ending("الكسرة الظاهرة", "Visible kasra", end)
        case .genitive where last == "َ" && !article && hint.part == .name && ArabicGrammar.knownDiptote(key):
            return Ending("الفتحة نيابة عن الكسرة", "Fatḥa in place of kasra", end,
                          ("هذا العلم ممنوع من الصرف في هذه القراءة.",
                           "This proper name takes diptote inflection in this reading."))
        case .jussive where last == "ْ":
            return Ending("السكون", "Sukun", end)
        case .jussive where last == "ِ" && next.hasPrefix("ال") && ["لم", "لما"].contains(previous):
            return Ending("السكون، وحُرِّك بالكسر لالتقاء الساكنين", "Sukun with a connecting kasra", end)
        default: return nil
        }
    }

    /// A short fragment may have received a default topic or predicate
    /// label before the sentence reader supplied a conflicting vowel. Only
    /// reconsider a bare, ordinary nominative when the proposed kasra, a
    /// genitive tag and a plausible earlier nominal head independently agree.
    /// The original nominative stays available. A selected or typed reading,
    /// a clitic, a letter sign or a linked analysis cannot be displaced.
    static func genitiveEvidence(_ prior: ArabicGrammar.Decision, reading: String,
                                 index: Int, words: [String], hints: [Hint?]) -> Bool {
        guard words.indices.contains(index), words.count == hints.count, index > 0,
              !prior.linkedReading, prior.role == "مبتدأ" || prior.role == "خبر",
              prior.state == "مرفوع", prior.carrier == words[index].count - 1,
              let last = reading.last?.unicodeScalars.first(where: ArabicMarks.short), last == "ِ" || last == "ٍ",
              let first = prior.reading.last?.unicodeScalars.first(where: ArabicMarks.short),
              first == "ُ" || first == "ٌ",
              let hint = hints[index], hint.part.nominal, hint.state == .genitive,
              hint.classScore >= 0.85, hint.stateScore >= 0.85, hint.linkScore >= 0.65, hint.headScore >= 0.60,
              let h = hint.head, h >= 0, h < index, let head = hints[h], head.part.nominal,
              !words.contains(where: { $0.unicodeScalars.contains(where: EngineGlyph.isMark) }),
              !words[index].hasSuffix("ي"), !words[index].hasSuffix("ى"), !words[index].hasSuffix("ا"),
              !ArabicGrammar.hasBoundPronoun(words[index]) || words[index].hasPrefix("ال")
        else { return false }
        switch hint.link {
        case .dependent: return h == index-1
        case .adjective: return head.state == .genitive
        default: return false
        }
    }

    /// Expose a tentative case even when the attachment remains unresolved.
    /// Never turn a predicted dependency into a governor without the local
    /// preposition, verb, or construct head needed for that interpretation.
    static func refine(_ old: ArabicGrammar.Decision, reading: String, index i: Int,
                       words: [String], hints: [Hint?],
                       preceding: [ArabicAnalysis.Word] = []) -> ArabicGrammar.Decision {
        guard words.indices.contains(i), hints.count == words.count, let hint = hints[i],
              hint.classScore >= 0.70, hint.stateScore >= 0.64, !old.linkedReading,
              let raw = ArabicMarks.units(words[i]), let form = ArabicMarks.units(reading),
              form.count == raw.count, form.count >= 2,
              zip(raw, form).allSatisfy({ $0[0] == $1[0] }),
              ArabicMarks.merge(words[i], reading, carrier: nil)?.full == reading,
              !old.cuts.contains(where: { $0 >= form.count - 1 && $0 > 2 })
        else { return old }
        let imperfect = hint.part == .imperfect
        guard (imperfect && [.indicative, .subjunctive, .jussive].contains(hint.state))
                || (hint.part.nominal && [.nominative, .accusative, .genitive].contains(hint.state))
        else { return old }

        func bare(_ text: String) -> String { String(text.unicodeScalars.filter { !EngineGlyph.isMark($0) }) }
        let key = bare(words[i])
        func realized(_ j: Int) -> String {
            let offset = preceding.count - (i-j)
            if preceding.indices.contains(offset) { return preceding[offset].full }
            return words[j]
        }
        let previous = i > 0 ? bare(words[i-1]) : ""
        let next = i+1 < words.count ? bare(words[i+1]) : ""
        let chained = previous.first == "و" || previous.first == "ف" && previous != "في"
        let prepStem = chained ? String(previous.dropFirst()) : previous
        let who = prepStem == "من" &&
            words[i-1].dropFirst(chained ? 1 : 0).first?.unicodeScalars.contains("َ") == true
        let explicitlyMin = prepStem == "من" &&
            words[i-1].dropFirst(chained ? 1 : 0).first?.unicodeScalars.contains("ِ") == true
        let verbalClause = imperfect && ((prepStem == "من" && !explicitlyMin) || prepStem == "حتى")
        let prep = !who && !verbalClause && ["في", "من", "إلى", "عن", "على", "منذ", "حتى"].contains(prepStem)
        func article(_ word: String) -> Bool {
            ["ال", "وال", "فال", "بال", "كال", "لل", "وبال", "فبال", "ولل", "فلل"].contains {
                word.hasPrefix($0) && word.count >= $0.count + 2
            }
        }
        let hasArticle = article(key)
        let prefix = ["وبال", "فبال", "وال", "فال", "بال", "كال", "ولل", "فلل", "لل", "ال"].first {
            key.hasPrefix($0) && key.count >= $0.count + 2
        }
        let stem = prefix.map { String(key.dropFirst($0.count)) } ?? key
        guard let sign = ending(hint, key: key, stem: stem, form: form, previous: prepStem, next: next,
                                article: hasArticle) else { return old }
        if let carrier = old.carrier, carrier < form.count-1, carrier != sign.carrier { return old }
        if !imperfect && !hasArticle && ArabicGrammar.hasBoundPronoun(words[i]) { return old }
        if imperfect {
            guard let initial = key.first, "أنيت".contains(initial), !hasArticle, !prep else { return old }
        } else if ["الذي", "التي", "الآن", "الذين", "اللاتي", "هذا", "هذه", "هو", "هي"].contains(key) {
            return old
        }
        let state = hint.state.label
        let generic = old.role == "مبتدأ" || old.role == "خبر"
        if old.hasResolvedRole && !old.uncertain && old.reading == reading &&
            !(generic && words.count > 5 && hint.linkScore >= 0.85 && hint.headScore >= 0.75) { return old }
        if old.state != state.0 && !old.uncertain && words.count <= 5 &&
            !genitiveEvidence(old, reading: reading, index: i, words: words, hints: hints) { return old }
        if old.hasResolvedRole && old.state != state.0 && raw.last?.contains(where: ArabicMarks.short) == true {
            return old
        }
        var d = old
        d.reading = reading
        d.state = state.0
        d.stateEN = state.1
        d.sign = sign.ar
        d.signEN = sign.en
        d.pos = imperfect ? "فعل مضارع" : (hint.part == .adjective ? "صفة" : "اسم")
        d.posEN = imperfect ? "Imperfect verb" : (hint.part == .adjective ? "Adjective" : "Noun")
        d.uncertain = true
        d.carrier = sign.carrier
        d.pattern = nil
        d.root = nil
        d.governor = nil
        d.role = "غير محسوم"
        d.roleEN = "Unresolved"
        d.reason = "يرجّح السياق وبنية الكلمة هذا الإعراب، ويوافقه الضبط المقترح. لم يتبيّن العامل على وجه كافٍ."
        d.reasonEN = "Word form and context support this inflection. The governing construction remains unclear."
        if old.reading != reading && !d.alternatives.contains(old.reading) {
            d.alternatives.append(old.reading)
        }

        func explain(_ role: String, _ english: String, _ head: Int?, _ reason: String, _ why: String) {
            d.role = role
            d.roleEN = english
            d.governor = head
            d.reason = reason
            d.reasonEN = why
        }
        if imperfect {
            if hint.state == .indicative {
                explain("فعل مضارع", "Imperfect verb", nil,
                        "ترجّح الرفع، إذ لا يظهر في السياق القريب ناصب ولا جازم.",
                        "Indicative is plausible in the absence of a nearby mood particle.")
            } else if hint.state == .subjunctive && prepStem == "حتى" {
                explain("فعل مضارع", "Imperfect verb", i-1,
                        "تحتمل حتى الغاية هنا، ويكون النصب بأن مضمرة بعدها.",
                        "Ḥattā may mark the limit of the action, with an implicit an licensing the subjunctive.")
            } else if (hint.state == .subjunctive && ["لن", "كي", "أن"].contains(previous))
                        || (hint.state == .jussive && ["لم", "لما"].contains(previous)) {
                explain("فعل مضارع", "Imperfect verb", i-1,
                        "تقدّمت أداة تناسب إعراب المضارع في هذه القراءة.",
                        "The preceding particle supports the proposed verbal mood.")
            }
        } else if hint.state == .genitive && prep {
            explain("اسم مجرور", "Object of a preposition", i-1,
                    "سبق الاسم حرف جر، فاقتضى جرّه.", "The preceding preposition governs the genitive.")
        } else if let h = hint.head, h >= 0, h < i, let head = hints[h],
                  hint.linkScore >= 0.62, hint.headScore >= 0.55, head.classScore >= 0.65 {
            let verb = head.part == .imperfect || head.part == .perfect
            let headReading = realized(h)
            let voice = verb ? passive(headReading, part: head.part) : nil
            // A generic subject suggestion does not decide voice. Require
            // independent support from the actual preceding rendered word.
            // A hint and raw input alone cannot supply this corroboration.
            let displayed = preceding.count - (i-h)
            let renderedPassive = voice == true && preceding.indices.contains(displayed)
                && !preceding[displayed].protected && !preceding[displayed].limitedContext
                && bare(preceding[displayed].source) == bare(words[h])
                && ArabicMarks.merge(words[h], headReading, carrier: nil)?.full == headReading
            let nunated = headReading.last?.unicodeScalars.contains { ["ٌ","ٍ","ً"].contains($0) } == true
            if hint.link == .dependent && hint.state == .genitive && head.part.nominal && h == i-1
                && !nunated && !article(previous) && !ArabicGrammar.hasBoundPronoun(words[h]) {
                explain("مضاف إليه", "Genitive complement", h,
                        "يرجّح تعاقب الاسمين وجر الثاني أن الأول مضاف.", "Two adjacent nouns and a genitive second form suggest a construct.")
            } else if hint.link == .adjective && hint.part == .adjective && head.part.nominal
                        && head.state == hint.state && hasArticle == article(bare(words[h])) {
                explain("نعت", "Adjective", h,
                        "توافق الوصف والموصوف في التعريف والإعراب.", "The proposed modifier agrees with its head in definiteness and case.")
            } else if hint.link == .coordinated, head.part.nominal, head.state == hint.state,
                      h < i-1, ["و", "ف", "ثم", "بل", "أو", "أم"].contains(previous),
                      hints[i-1]?.part == .coordinating {
                explain("معطوف", "Coordinated noun", h,
                        "ظهر حرف عطف واتفق الاسمان في الإعراب.", "An overt conjunction links two nouns with matching case.")
            } else if verb && hint.state == .nominative && voice == true &&
                       (hint.link == .deputy || (hint.link == .subject && renderedPassive)) {
                explain("نائب فاعل", "Passive subject", h,
                        "يؤيّد بناء الفعل للمجهول ورفع الاسم نيابتَه عن الفاعل.",
                        "The passive vowel pattern and the nominative support a passive subject.")
            } else if verb && hint.link == .object && hint.state == .accusative {
                explain("مفعول به", "Direct object", h,
                        "يرجّح نصب الاسم وتعلّقه بالفعل وقوع الحدث عليه.", "The accusative and the preceding verb suggest a direct object.")
            } else if verb && hint.link == .subject && hint.state == .nominative && voice != true {
                explain("فاعل", "Subject", h,
                        "يرجّح رفع الاسم وتعلّقه بالفعل أنه الفاعل.", "The nominative and the preceding verb suggest a subject.")
            }
        }
        if let why = sign.explanation {
            d.reason += " " + why.0
            d.reasonEN += " " + why.1
        }
        return d
    }
}
