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
                hints[i] = Hint(part: part, link: link, state: state,
                                head: head != i && (start..<end).contains(head) ? head : nil,
                                partScore: pos.1, linkScore: relation.1, stateScore: tag.1, headScore: distance.1)
            }
            start = end
        }
        return hints
    }
}

extension ArabicSyntax {
    /// Expose a tentative case even when the attachment remains unresolved.
    /// Never turn a predicted dependency into a governor without the local
    /// preposition, verb, or construct head needed for that interpretation.
    static func refine(_ old: ArabicGrammar.Decision, reading: String, index i: Int,
                       words: [String], hints: [Hint?]) -> ArabicGrammar.Decision {
        guard words.indices.contains(i), hints.count == words.count, let hint = hints[i],
              hint.partScore >= 0.70, hint.stateScore >= 0.64,
              let raw = ArabicMarks.units(words[i]), let form = ArabicMarks.units(reading),
              form.count == raw.count, form.count >= 2,
              zip(raw, form).allSatisfy({ $0[0] == $1[0] }),
              let last = form.last, !old.cuts.contains(where: { $0 >= form.count - 1 && $0 > 2 })
        else { return old }
        let imperfect = hint.part == .imperfect
        guard (imperfect && [.indicative, .subjunctive, .jussive].contains(hint.state))
                || (hint.part.nominal && [.nominative, .accusative, .genitive].contains(hint.state))
        else { return old }

        func bare(_ text: String) -> String { String(text.unicodeScalars.filter { !EngineGlyph.isMark($0) }) }
        let key = bare(words[i])
        let previous = i > 0 ? bare(words[i-1]) : ""
        let next = i+1 < words.count ? bare(words[i+1]) : ""
        let vowel = last.first(where: ArabicMarks.short)
        let prep = ["في", "من", "إلى", "عن", "على", "منذ", "حتى"].contains(previous)
        let hasArticle = key.hasPrefix("ال")
        let supported = key.hasSuffix("ا") && form[form.count-2].contains("ً")
        let plural = key.hasSuffix("ات") && !["أوقات", "أبيات", "أصوات", "أموات", "نبات", "ثبات"]
            .contains(hasArticle ? String(key.dropFirst(2)) : key)
        // Do not generalize a short-vowel rule to a letter sign or a suffix.
        if old.carrier.map({ $0 < form.count-1 }) == true && !supported { return old }
        if key.hasSuffix("ون") || key.hasSuffix("ين") || key.hasSuffix("ان") || key.hasSuffix("وا")
            || key.hasSuffix("ى") || (key.hasSuffix("ا") && !supported) { return old }
        if imperfect {
            guard let initial = key.first, "أنيت".contains(initial), !hasArticle, !prep else { return old }
        } else if ["الذي", "التي", "الآن", "الذين", "اللاتي", "هذا", "هذه", "هو", "هي"].contains(key) {
            return old
        }
        var sign: (String, String)
        switch hint.state {
        case .nominative where vowel == "ُ" || vowel == "ٌ", .indicative where vowel == "ُ":
            sign = ("الضمة الظاهرة", "Visible damma")
        case .accusative where plural && (vowel == "ِ" || vowel == "ٍ"):
            sign = ("الكسرة نيابة عن الفتحة", "Kasra in place of fatha")
        case .accusative where vowel == "َ" || vowel == "ً" || supported, .subjunctive where vowel == "َ":
            sign = ("الفتحة الظاهرة", "Visible fatha")
        case .genitive where vowel == "ِ" || vowel == "ٍ":
            sign = ("الكسرة الظاهرة", "Visible kasra")
        case .jussive where vowel == "ْ":
            sign = ("السكون", "Sukun")
        case .jussive where vowel == "ِ" && next.hasPrefix("ال") && ["لم", "لمّا"].contains(previous):
            sign = ("السكون، وحُرِّك بالكسر لالتقاء الساكنين", "Sukun with a connecting kasra")
        default: return old
        }
        let state = hint.state.label
        if old.hasResolvedRole && !old.uncertain && old.reading == reading { return old }
        if old.state != state.0 && !old.uncertain && words.count <= 5 { return old }
        if old.hasResolvedRole && old.state != state.0 && raw.last?.contains(where: ArabicMarks.short) == true {
            return old
        }
        var d = old
        d.reading = reading
        d.state = state.0
        d.stateEN = state.1
        d.sign = sign.0
        d.signEN = sign.1
        d.pos = imperfect ? "فعل مضارع" : (hint.part == .adjective ? "صفة" : "اسم")
        d.posEN = imperfect ? "Imperfect verb" : (hint.part == .adjective ? "Adjective" : "Noun")
        d.uncertain = true
        d.carrier = form.count - (supported ? 2 : 1)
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
            } else if (hint.state == .subjunctive && ["لن", "كي", "أن"].contains(previous))
                        || (hint.state == .jussive && ["لم", "لما"].contains(previous)) {
                explain("فعل مضارع", "Imperfect verb", i-1,
                        "تقدّمت أداة تناسب إعراب المضارع في هذه القراءة.",
                        "The preceding particle supports the proposed verbal mood.")
            }
        } else if hint.state == .genitive && prep {
            explain("اسم مجرور", "Object of a preposition", i-1,
                    "سبق الاسم حرف جر، ووافقت الكسرة هذا التركيب.", "The preceding preposition and the kasra agree.")
        } else if let h = hint.head, h >= 0, h < i, let head = hints[h],
                  hint.linkScore >= 0.62, hint.headScore >= 0.55, head.partScore >= 0.65 {
            let verb = head.part == .imperfect || head.part == .perfect
            if hint.link == .dependent && hint.state == .genitive && head.part.nominal && h == i-1
                && !previous.hasPrefix("ال") && !previous.hasSuffix("ه") && !previous.hasSuffix("ها") {
                explain("مضاف إليه", "Genitive complement", h,
                        "يرجّح تعاقب الاسمين وجر الثاني أن الأول مضاف.", "Two adjacent nouns and a genitive second form suggest a construct.")
            } else if hint.link == .adjective && hint.part == .adjective && head.part.nominal
                        && head.state == hint.state && hasArticle == bare(words[h]).hasPrefix("ال") {
                explain("نعت", "Adjective", h,
                        "توافق الوصف والموصوف في التعريف والإعراب.", "The proposed modifier agrees with its head in definiteness and case.")
            } else if verb && hint.link == .object && hint.state == .accusative {
                explain("مفعول به", "Direct object", h,
                        "يرجّح نصب الاسم وتعلّقه بالفعل وقوع الحدث عليه.", "The accusative and the preceding verb suggest a direct object.")
            } else if verb && hint.link == .subject && hint.state == .nominative {
                explain("فاعل", "Subject", h,
                        "يرجّح رفع الاسم وتعلّقه بالفعل أنه الفاعل.", "The nominative and the preceding verb suggest a subject.")
            }
        }
        return d
    }
}
