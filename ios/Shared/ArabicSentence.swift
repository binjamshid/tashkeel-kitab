import Accelerate
import CryptoKit
import Foundation

/// Immutable, bounded sentence inference. TKBIDI01 is a fixed layout of
/// half-precision numbers. Only developer-approved local bytes are loaded.
struct ArabicSentence: Sendable {
    struct Reading: Sendable {
        let full: String
        let probabilities: [Float]
        let next: String?

        /// Prefer explicit grammar where the context actually resolves it.
        /// Otherwise select a complete reading, retaining the other for review.
        func select(local: String, decision: ArabicGrammar.Decision, words: Int, allLabeled: Bool,
                    pending: Bool = false, fixedContext: Bool = false) -> String {
            // In a governed sound feminine plural the kasra marks the
            // accusative, even without a written vowel on the preceding verb.
            // Keep nunation and the host together, including before a suffix.
            if pending, decision.state == "منصوب", decision.sign.contains("الكسرة"),
               decision.governor != nil, let carrier = decision.carrier,
               let units = ArabicMarks.units(local), units.indices.contains(carrier),
               units[carrier].contains(where: { $0 == "ِ" || $0 == "ٍ" }) {
                return local
            }
            // An accepted word may fix the case of the pending word while
            // leaving the internal vowels of that word open to interpretation.
            if pending, fixedContext, !decision.linkedReading, decision.pos != "حرف",
               !decision.pos.hasPrefix("فعل"), let i = decision.carrier, i == probabilities.count-1 {
                let current = ArabicSelection.labels(local), candidate = ArabicSelection.labels(full)
                if current.count == probabilities.count, candidate.count == current.count,
                   current.indices.contains(i), current[i] == candidate[i],
                   current.indices.allSatisfy({ current[$0] == candidate[$0] || probabilities[$0] >= 0.80 }) {
                    return full
                }
            }
            if pending, !fixedContext, !decision.linkedReading {
                let best = ArabicSelection.labels(full)
                let current = ArabicSelection.labels(local)
                let speaker = decision.pos.hasPrefix("فعل ماض") && full.last?.unicodeScalars.first == "ت"
                if !speaker, best.count == probabilities.count, current.count == best.count, !best.isEmpty {
                    if allLabeled && !decision.uncertain && decision.state == "مجرور",
                       let index = decision.carrier, current.indices.contains(index),
                       (current[index] & 7) != (best[index] & 7) { return local }
                    // Only consider an actual runner-up for the pending word.
                    // Genitives, substitute kasras and attached pronouns retain
                    // their own evidence. Do not exchange just a suffix mark.
                    if let confidence = probabilities.last, confidence < 0.60,
                       best.last.map({ $0 & 7 == 6 }) == true, let next,
                       decision.state != "مجرور", !decision.sign.contains("الكسرة"),
                       decision.carrier.map({ $0 == best.count-1 }) ?? true,
                       decision.role != "اسم مجرور", decision.role != "مضاف إليه",
                       decision.pos != "حرف", let alternative = ArabicMarks.units(next),
                       alternative.count == best.count,
                       next.dropLast() == full.dropLast(),
                       alternative.last?.first == full.last?.unicodeScalars.first,
                       !alternative[best.count-1].contains("ِ") {
                        return next
                    }
                    // A cropped prefix frequently starts inside a clause. Use
                    // the full predicted reading when all disputed positions
                    // are supported. Linked grammar has already taken priority.
                    if current != best && best.indices.allSatisfy({
                        current[$0] == best[$0] || probabilities[$0] >= 0.65
                    }) { return full }
                }
            }
            guard local != full else { return local }
            if pending {
                // A three-word suffix often begins inside a longer clause.
                // A generic topic/predicate parse is not strong evidence.
                // In particular, preserve an inflected first-person verb:
                // its subject suffix governs the next pending object.
                if decision.pos.hasPrefix("فعل") && decision.state != "غير محسوم" { return local }
                if decision.governor != nil && (decision.role == "فاعل" || decision.role.hasPrefix("مفعول به")
                    || decision.role == "نعت" || decision.role == "مضاف إليه") { return local }
                if !decision.uncertain && (decision.pos == "حرف"
                    || decision.role == "اسم مجرور" || decision.role == "نائب فاعل"
                    || decision.role == "اسم لا" || decision.role.hasPrefix("اسم إن")
                    || decision.role.hasPrefix("خبر إن") || decision.role.hasPrefix("خبر كان")
                    || decision.carrier.map({ $0 < probabilities.count - 1 }) == true) {
                    return local
                }
                return full
            }
            // Compare the positions that actually distinguish the readings.
            // Strong lexical evidence can repair a stem even if the sentence
            // has a plausible first parse. Never splice two vocalizations.
            if !fixedContext && !decision.linkedReading && decision.role != "نائب فاعل" {
                let prior = ArabicSelection.labels(local)
                let candidate = ArabicSelection.labels(full)
                if !prior.isEmpty, prior.count == candidate.count, candidate.count == probabilities.count {
                    let disputed = prior.indices.filter { prior[$0] != candidate[$0] }
                    // Strong internal evidence does not change a settled
                    // genitive, including the carrier before a pronoun.
                    if allLabeled && !decision.uncertain && decision.state == "مجرور",
                       let index = decision.carrier, prior.indices.contains(index),
                       (prior[index] & 7) != (candidate[index] & 7) { return local }
                    let threshold: Float = (!allLabeled && words > 6) ? 0.5 : 0.85
                    if !disputed.isEmpty && disputed.allSatisfy({ probabilities[$0] > threshold })
                        && (words >= 4 || (!allLabeled && !decision.hasResolvedRole)) {
                        return full
                    }
                }
            }
            if allLabeled && words <= 6 && !decision.uncertain { return local }
            if decision.hasResolvedRole && !decision.uncertain &&
                (decision.carrier.map { $0 < probabilities.count - 1 } == true ||
                 ["مضاف إليه", "اسم مجرور", "نائب فاعل"].contains(decision.role)) {
                return local
            }
            if words <= 3 && (probabilities.min() ?? 0) < 0.75 { return local }
            return full
        }
    }

    static let byteCount = 4_567_526
    static let keyboardBytes = 621_542
    static let wideKeyboardBytes = 1_671_206
    private let hidden: Int
    let keyboardOnly: Bool
    static let widths = [16, 32, 64, 128]
    static let alphabet = Array("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)
    private static let marks = Array("ًٌٍَُِْ".unicodeScalars)
    private static let letters = Dictionary(uniqueKeysWithValues: alphabet.enumerated().map { ($1, $0+1) })
    private let embeddings: [[Float]]
    private let layers: [Layer]
    private let head: [Float]
    private let bias: [Float]

    static func load(url: URL?, expectedDigest: String, byteCount: Int, magic: String) -> [Float]? {
        guard let url, url.isFileURL, (url.host ?? "").isEmpty,
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, info.fileSize == byteCount,
              let bytes = try? Data(contentsOf: url), bytes.count == byteCount,
              bytes.starts(with: magic.utf8),
              SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == expectedDigest
        else { return nil }
        var weights = [Float](repeating: 0, count: (bytes.count - 8) / 2)
        let count = weights.count
        let status = bytes.withUnsafeBytes { raw in
            weights.withUnsafeMutableBytes { values in
                var source = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: raw.baseAddress!.advanced(by: 8)),
                                           height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
                var target = vImage_Buffer(data: values.baseAddress, height: 1, width: vImagePixelCount(count),
                                           rowBytes: count * 4)
                return vImageConvert_Planar16FtoPlanarF(&source, &target, 0)
            }
        }
        guard status == kvImageNoError, weights.allSatisfy({ $0.isFinite }) else { return nil }
        return weights
    }

    init?(url: URL?, expectedDigest: String, keyboard: Bool = false) {
        keyboardOnly = keyboard
        // The largest prefix and editor have the same tensor dimensions.
        // The requested surface, full size, header and digest must all match.
        let layout: (width: Int, bytes: Int, magic: String)
        if keyboard {
            guard let url, url.isFileURL, (url.host ?? "").isEmpty,
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
            switch size {
            case Self.keyboardBytes: layout = (64, Self.keyboardBytes, "TKKEYS01")
            case Self.wideKeyboardBytes: layout = (112, Self.wideKeyboardBytes, "TKKEYS02")
            case Self.byteCount: layout = (192, Self.byteCount, "TKKEYS03")
            default: return nil
            }
        } else { layout = (192, Self.byteCount, "TKBIDI01") }
        hidden = layout.width
        guard let weights = Self.load(url: url, expectedDigest: expectedDigest,
                                      byteCount: layout.bytes, magic: layout.magic) else { return nil }
        var offset = 0
        func take(_ n: Int) -> [Float] {
            defer { offset += n }
            return Array(weights[offset..<(offset+n)])
        }
        embeddings = [take(145 * 80), take(17 * 16), take(17 * 16), take(15 * 16)]
        let h = hidden
        var recurrent = [Layer]()
        for i in 0..<6 {
            let input = i < 2 ? 128 : 2 * h
            recurrent.append(Layer(x: take(input * 4 * h), recurrent: take(h * 4 * h), bias: take(4 * h)))
        }
        layers = recurrent
        head = take(15 * 2 * h)
        bias = take(15)
        guard offset == weights.count else { return nil }
    }

    struct Layer: Sendable {
        let x, recurrent, bias: [Float]

        func run(input: [Float], width: Int, reverse: Bool, output: inout [Float]) -> Bool {
            let h = bias.count / 4, stride = bias.count
            let n = input.count / width
            var matrix = [Float](repeating: 0, count: width * stride)
            cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(width), Int32(stride),
                        Int32(n), 1, input, Int32(n), x, Int32(n), 0, &matrix, Int32(stride))
            var gate = [Float](repeating: 0, count: stride)
            var activated = gate
            var state = [Float](repeating: 0, count: h)
            var previous = state
            var tmp = state
            var half: Float = 0.5, offset: Float = 0.5, length = Int32(stride), size = Int32(h)
            let count = vDSP_Length(h)
            return matrix.withUnsafeBufferPointer { rows in
                output.withUnsafeMutableBufferPointer { result in
                    for step in 0..<width {
                        if step % 16 == 0 && Task.isCancelled { return false }
                        let t = reverse ? width - 1 - step : step
                        vDSP_vadd(rows.baseAddress! + t * stride, 1, bias, 1, &gate, 1, count * 4)
                        cblas_sgemv(CblasRowMajor, CblasNoTrans, Int32(stride), size, 1, recurrent,
                                    size, previous, 1, 1, &gate, 1)
                        // Gate order is input, forget, candidate, output.
                        // sigmoid(z) = (1 + tanh(z / 2)) / 2.
                        gate.withUnsafeMutableBufferPointer { buf in
                            let p = buf.baseAddress!
                            vDSP_vsmul(p, 1, &half, p, 1, count * 2)
                            vDSP_vsmul(p + 3*h, 1, &half, p + 3*h, 1, count)
                        }
                        vvtanhf(&activated, gate, &length)
                        activated.withUnsafeMutableBufferPointer { buf in
                            let p = buf.baseAddress!
                            vDSP_vsmsa(p, 1, &half, &offset, p, 1, count * 2)
                            vDSP_vsmsa(p + 3*h, 1, &half, &offset, p + 3*h, 1, count)
                            vDSP_vmul(p, 1, p + 2*h, 1, &tmp, 1, count)
                            state.withUnsafeMutableBufferPointer { cells in
                                vDSP_vma(p + h, 1, cells.baseAddress!, 1, tmp, 1, cells.baseAddress!, 1, count)
                            }
                            vvtanhf(&tmp, state, &size)
                            vDSP_vmul(tmp, 1, p + 3*h, 1, &previous, 1, count)
                        }
                        (result.baseAddress! + t * 2*h + (reverse ? h : 0)).update(from: previous, count: h)
                    }
                    return true
                }
            }
        }
    }

    private struct Token {
        let units: [[Unicode.Scalar]]
        let features: [[Int]]
        var count: Int { units.count }

        init?(_ word: String) {
            guard let units = ArabicMarks.units(word), units.count <= 32 else { return nil }
            var features = [[Int]]()
            for (i, letter) in units.enumerated() {
                guard let base = letters[letter[0]] else { return nil }
                var hint = 0
                for scalar in letter.dropFirst() {
                    if scalar == "ّ" {
                        guard hint < 8 else { return nil }
                        hint += 8
                    } else if let vowel = marks.firstIndex(of: scalar) {
                        guard hint & 7 == 0 else { return nil }
                        hint += vowel+1
                    } else if scalar != "ٰ" { return nil }
                }
                guard hint != 15 else { return nil }
                let symbol = base + (i == 0 ? 36 : 0) + (i+1 == units.count ? 72 : 0)
                features.append([symbol, min(i+1, 16), min(units.count-i, 16), hint])
            }
            self.units = units
            self.features = features
        }

        func reading(_ logits: [Float], startingAt offset: Int) -> Reading? {
            var best = [Int](), probabilities = [Float]()
            var alternate: (margin: Float, index: Int, code: Int)?
            for i in units.indices {
                let start = (offset+i)*15
                let lock = features[i][3]
                var first = -1, second = -1
                for c in 0..<15 where (lock & 8 == 0 || c & 8 != 0) && (lock & 7 == 0 || c & 7 == lock & 7) {
                    if first < 0 || logits[start+c] > logits[start+first] {
                        second = first
                        first = c
                    } else if second < 0 || logits[start+c] > logits[start+second] {
                        second = c
                    }
                }
                guard first >= 0 else { return nil }
                let peak = logits[start+first]
                var mass: Float = 0
                for c in 0..<15 { mass += expf(logits[start+c] - peak) }
                best.append(first)
                probabilities.append(1 / mass)
                if second >= 0 {
                    let margin = peak - logits[start+second]
                    if margin < (alternate?.margin ?? 1.25) { alternate = (margin, i, second) }
                }
            }
            func realize(_ choices: [Int]) -> String {
                var result = String.UnicodeScalarView()
                for (letter, code) in zip(units, choices) {
                    result.append(contentsOf: letter)
                    guard !letter.contains("ٰ") else { continue }
                    if code >= 8 && !letter.contains("ّ") { result.append("ّ") }
                    if code & 7 > 0 {
                        let vowel = marks[(code & 7) - 1]
                        if !letter.contains(vowel) { result.append(vowel) }
                    }
                }
                return String(result)
            }
            let full = realize(best)
            var next: String?
            if let alternate {
                best[alternate.index] = alternate.code
                let option = realize(best)
                if option != full { next = option }
            }
            return Reading(full: full, probabilities: probabilities, next: next)
        }
    }

    private func score(_ tokens: ArraySlice<Token>) -> [Reading]? {
        let length = tokens.reduce(0) { $0 + $1.count }
        guard length > 0, let width = Self.widths.first(where: { $0 >= length }) else { return nil }
        var input = [Float]()
        input.reserveCapacity(width*128)
        for token in tokens {
            for row in token.features {
                for k in 0..<4 {
                    let n = k == 0 ? 80 : 16, start = n * row[k]
                    input.append(contentsOf: embeddings[k][start..<(start+n)])
                }
            }
        }
        input.append(contentsOf: repeatElement(0, count: (width - length) * 128))
        let h = hidden
        for pair in 0..<3 {
            var out = [Float](repeating: 0, count: width * 2 * h)
            for direction in 0...1 {
                guard !Task.isCancelled, layers[pair*2+direction].run(input: input, width: width,
                                                                      reverse: direction == 1, output: &out)
                else { return nil }
            }
            input = out
        }
        var logits = [Float](repeating: 0, count: length*15)
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(length), 15, Int32(2*h),
                    1, input, Int32(2*h), head, Int32(2*h), 0, &logits, 15)
        for i in logits.indices { logits[i] += bias[i%15] }
        var result = [Reading](), offset = 0
        for token in tokens {
            guard let prediction = token.reading(logits, startingAt: offset) else { return nil }
            result.append(prediction)
            offset += token.count
        }
        return result
    }

    /// Score windows of whole words and use overlapping context at both
    /// seams. Unsupported words separate runs and retain the prior analysis.
    func predict(_ words: [String]) -> [Reading?]? {
        var results = [Reading?](repeating: nil, count: words.count)
        if keyboardOnly {
            // Only the current composition receives a proposal. Do not
            // return a backward-context result for any accepted word.
            var recent = [Token]()
            for word in words.suffix(3).reversed() {
                guard let token = Token(word) else { break }
                recent.append(token)
            }
            guard !recent.isEmpty else { return results }
            guard let last = score(Array(recent.reversed())[...])?.last else { return nil }
            results[words.count-1] = last
            return results
        }
        var start = 0
        while start < words.count {
            var tokens = [Token](), total = 0
            while start + tokens.count < words.count,
                  let token = Token(words[start + tokens.count]) {
                tokens.append(token)
            }
            guard !tokens.isEmpty else { start += 1; continue }
            var left = 0, right = 0, assigned = 0
            while assigned < tokens.count {
                while right < tokens.count && total + tokens[right].count <= 128 {
                    total += tokens[right].count
                    right += 1
                }
                guard right > assigned, let readings = score(tokens[left..<right]) else { return nil }
                var stop = right
                if right < tokens.count {
                    var overlap = 0
                    while stop > assigned+1 && overlap + tokens[stop-1].count <= 18 {
                        stop -= 1
                        overlap += tokens[stop].count
                    }
                }
                for k in assigned..<stop { results[start+k] = readings[k-left] }
                assigned = stop
                var keep = assigned, span = 0
                while keep > left && span + tokens[keep-1].count <= 18 {
                    keep -= 1
                    span += tokens[keep].count
                }
                while left < keep { total -= tokens[left].count; left += 1 }
            }
            start += tokens.count
        }
        return results
    }
}
