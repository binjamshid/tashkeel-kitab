import CryptoKit
import Foundation

/// An offset only identifies an occurrence within the revision that produced it.
struct ArabicAnalysis: Sendable {
    struct Word: Identifiable, Sendable {
        let id: Int
        let source: String
        let full: String
        let decision: ArabicGrammar.Decision
        let governor: Int?
        let alternatives: [String]
        let protected: Bool
        let conflict: Bool
        let limitedContext: Bool
        var range: NSRange { NSRange(location: id, length: source.utf16.count) }
        var parts: [String] {
            let units = Array(full)
            let bounds = [0] + decision.cuts.filter { $0 < units.count } + [units.count]
            return zip(bounds, bounds.dropFirst()).map { String(units[$0..<$1]) }
        }
    }

    let forms: VocalizedForms
    let words: [Word]
    let completion: String
    let modelAvailable: Bool
    let referenceAvailable: Bool
    let partial: Bool
}

/// Never rebuild the user's string from normalized tokens. Only append compatible
/// marks to original, aligned letters and leave all other ranges byte-for-byte.
enum ArabicMarks {
    static func units(_ text: String) -> [[Unicode.Scalar]]? {
        var letters: [[Unicode.Scalar]] = []
        for s in text.unicodeScalars {
            if EngineGlyph.bases.contains(s) {
                letters.append([s])
            } else if EngineGlyph.isMark(s), !letters.isEmpty {
                letters[letters.count - 1].append(s)
            } else { return nil }
        }
        return letters.isEmpty ? nil : letters
    }

    static func short(_ s: Unicode.Scalar) -> Bool {
        EngineGlyph.isMark(s) && !EngineGlyph.isInternalEnding(s)
    }

    static func merge(_ raw: String, _ reading: String, carrier: Int?) -> VocalizedForms? {
        guard let original = units(raw), let proposed = units(reading),
              original.count == proposed.count else { return nil }
        var full = "", inner = "", endings = ""
        for i in original.indices {
            let source = original[i]
            guard source[0] == proposed[i][0] else { return nil }
            for s in source {
                full.unicodeScalars.append(s)
                inner.unicodeScalars.append(s)
                endings.unicodeScalars.append(s)
            }
            let locked = source.dropFirst()
            let marks = proposed[i].dropFirst()
            guard Set(locked).count == locked.count, Set(marks).count == marks.count,
                  locked.filter(short).count <= 1, marks.filter(short).count <= 1 else { return nil }
            if let a = locked.first(where: short), let b = marks.first(where: short), a != b {
                return nil
            }
            let combined = Set(locked).union(marks)
            guard !(combined.contains("ّ") && combined.contains("ْ")) else { return nil }
            for mark in marks where !locked.contains(mark) {
                full.unicodeScalars.append(mark)
                if i == carrier && short(mark) {
                    endings.unicodeScalars.append(mark)
                } else {
                    inner.unicodeScalars.append(mark)
                }
            }
        }
        return VocalizedForms(raw: raw, full: full, internalOnly: inner, endings: endings)
    }
}

private struct ArabicSpan {
    let id: Int
    let word: String
    let prefix: String
    let clause: Int

    /// Only a complete recognized grapheme can join an Arabic run.
    static func tokenize(_ text: String) -> (spans: [Self], trailing: String)? {
        var spans: [Self] = []
        var offset = 0, clause = 0, start = 0
        var word = "", prefix = ""
        func flush() {
            if !word.isEmpty {
                spans.append(Self(id: start, word: word, prefix: prefix, clause: clause))
                word = ""
                prefix = ""
            }
        }
        for character in text {
            if offset % 1024 == 0 && Task.isCancelled { return nil }
            let scalars = character.unicodeScalars
            if let base = scalars.first, EngineGlyph.bases.contains(base),
               scalars.dropFirst().allSatisfy(EngineGlyph.isMark) {
                if word.isEmpty { start = offset }
                word.append(character)
            } else {
                flush()
                prefix.append(character)
                if character != " " && character != "\t" && character != "\u{a0}" { clause += 1 }
            }
            offset += character.utf16.count
        }
        flush()
        return (spans, prefix)
    }
}

extension TashkeelEngine {
    func keyboardForms(for text: String, scorer: ArabicScorer? = nil) -> VocalizedForms? {
        guard text.utf16.prefix(Self.maximumUTF16Length + 1).count <= Self.maximumUTF16Length else { return nil }
        return analyze(text, keyboard: true, scorer: scorer)?.forms
    }

    func analyze(_ text: String, choices: [Int: String] = [:], keyboard: Bool = false,
                 scorer: ArabicScorer? = nil) -> ArabicAnalysis? {
        guard let (spans, trailing) = ArabicSpan.tokenize(text), !Task.isCancelled else { return nil }
        let evidence = keyboard ? nil : ArabicWitness.shared.lookup(text)
        let references = evidence?.protectedWords ?? [:]
        var words: [ArabicAnalysis.Word] = []
        var full = "", inner = "", endings = ""
        var partial = evidence?.truncated == true
        var completion = ""
        func append(_ prefix: String, _ result: VocalizedForms) {
            full += prefix + result.full
            inner += prefix + result.internalOnly
            endings += prefix + result.endings
        }
        var start = 0
        // Retain overlapping neighbors at both edges of an oversized clause.
        // The central range alone owns output. No slicing inside words.
        while start < spans.count {
            if Task.isCancelled { return nil }
            var end = start
            let clause = spans[start].clause
            while end < spans.count && spans[end].clause == clause { end += 1 }
            var cursor = start
            while cursor < end {
                if Task.isCancelled { return nil }
                let stop = min(end, cursor + 64)
                let range = max(start, cursor - 6)..<min(end, stop + 6)
                let context = Array(spans[range])
                let clipped = range.lowerBound > start || range.upperBound < end
                let input = context.map { span -> String in
                    let override = references[span.id] ?? choices[span.id]
                    guard let override else { return span.word }
                    return ArabicMarks.merge(span.word, override, carrier: nil)?.full ?? span.word
                }
                let bounded = input.map { $0.utf16.count <= 128 ? $0 : "" }
                let joined = bounded.joined(separator: " ")
                let baseline: [String]
                if joined.utf16.count <= Self.maximumUTF16Length,
                   let projected = forms(for: joined)?.full.components(separatedBy: " "),
                   projected.count == context.count {
                    baseline = projected
                } else {
                    baseline = bounded.map { forms(for: $0)?.full ?? $0 }
                }
                let ranked = scorer?.predict(bounded, baseline: baseline, leftOnly: keyboard) ?? baseline
                let decisions = ArabicGrammar.analyze(bounded, baseline: ranked.count == bounded.count ? ranked : baseline, pending: keyboard && range.upperBound == spans.count)
                guard decisions.count == context.count else { return nil }
                let useSelector = scorer != nil && !keyboard && ranked.count == context.count
                let allLabeled = decisions.allSatisfy(\.hasResolvedRole)
                for index in cursor..<stop {
                    let i = index - range.lowerBound
                    let span = context[i]
                    let original = span.word
                    let decision = decisions[i]
                    let locked = references[span.id]
                    let override = choices[span.id]
                    let selected: String
                    if useSelector, !bounded[i].isEmpty, let policy = ReadingPolicy.bundled {
                        selected = policy.select(decision, original: original, prior: baseline[i],
                                                 ranked: ranked[i], allLabeled: allLabeled)
                    } else if useSelector && !allLabeled && !original.unicodeScalars.contains(where: EngineGlyph.isMark) {
                        selected = ranked[i]
                    } else {
                        selected = decision.reading
                    }
                    let chosen = locked ?? override ?? (evidence?.verbatimVerse == true ? original : selected)
                    let candidate = ArabicMarks.merge(original, chosen, carrier: decision.displayEnding(in: original))
                    let literal = VocalizedForms(raw: original, full: original, internalOnly: original)
                    let tooLong = bounded[i].isEmpty
                    partial = partial || tooLong || clipped
                    let result = tooLong ? literal : candidate ?? literal
                    append(span.prefix, result)
                    // In correction-only mode, retain every already marked grapheme as a unit.
                    let filled = zip(original, result.full).map { before, after in
                        before.unicodeScalars.count > 1 ? before : after
                    }
                    completion += span.prefix + String(filled)
                    var alternatives: [String] = []
                    if locked == nil && !tooLong {
                        for alternative in decision.alternatives + [decision.reading, baseline[i]] {
                            guard let value = ArabicMarks.merge(original, alternative, carrier: decision.carrier)?.full,
                                  value != result.full, value != original, !alternatives.contains(value) else { continue }
                            alternatives.append(value)
                        }
                    }
                    let governor = decision.governor.flatMap { context.indices.contains($0) ? context[$0].id : nil }
                    let incompatible = ArabicMarks.merge(result.full, decision.reading, carrier: nil) == nil
                        || (selected != decision.reading && result.full != decision.reading && decision.carrier != nil)
                    words.append(.init(id: span.id, source: original, full: result.full, decision: decision,
                                       governor: governor, alternatives: alternatives, protected: locked != nil,
                                       conflict: candidate == nil || incompatible, limitedContext: clipped || tooLong))
                }
                cursor = stop
            }
            start = end
        }
        full += trailing
        inner += trailing
        endings += trailing
        let output = VocalizedForms(raw: text, full: full, internalOnly: inner, endings: endings,
                                    alternatives: words.last?.alternatives ?? [])
        return ArabicAnalysis(forms: output, words: words, completion: completion + trailing, modelAvailable: scorer != nil && (keyboard || ReadingPolicy.bundled != nil),
                              referenceAvailable: evidence?.hasQuran == true && evidence?.hasNotes == true,
                              partial: partial)
    }
}

/// Validation-fitted whole-word choices for unresolved or ambiguous readings.
/// Keep the selection rules in sync with scripts/calibrate_editor.py.
struct ReadingPolicy: Decodable {
    let schema: Int
    let rules: [String: Int]
    let exceptions: [String]

    // The pinned JSON stores three consecutive combining marks in candidate
    // order. Swift String keys compare canonically, so e.g. fatha-sukun-fatha
    // and fatha-fatha-sukun collide. Separate them before dictionary decoding.
    private static func ordered(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if ArabicMarks.short(scalar) { result.append("|") }
            result.append(scalar)
        }
        return String(result)
    }

    static let bundled: ReadingPolicy? = {
        guard let url = Bundle.main.url(forResource: "ArabicScorer-policy", withExtension: "json"),
              let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count <= 128_000,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() ==
                "17da34e6fb7826325dc5d597c78018a9cd362bff11f79d511009d29769b2c7c2",
              let json = String(data: data, encoding: .utf8),
              let policy = try? JSONDecoder().decode(Self.self, from: Data(ordered(json).utf8)),
              policy.schema == 1, !policy.rules.isEmpty, policy.rules.values.allSatisfy({ (0...2).contains($0) })
        else { return nil }
        return policy
    }()

    func select(_ d: ArabicGrammar.Decision, original: String, prior: String, ranked: String,
                allLabeled: Bool) -> String {
        func mark(_ text: String) -> String {
            guard let ending = text.last, let vowel = ending.unicodeScalars.first(where: ArabicMarks.short)
            else { return "-" }
            return String(vowel)
        }
        // A named role can still be a guess. In an otherwise labeled clause
        // reconsider only that word, never substituting a suffix vote for case.
        if allLabeled && (!d.uncertain || (d.carrier != nil && d.carrier != original.count - 1)) {
            return d.reading
        }
        let a = mark(prior), b = mark(ranked), c = mark(d.reading)
        // A partial mark elsewhere does not decide an unmarked case vowel.
        // Keep the original analysis unless the model offers a different vowel.
        let marked = original.unicodeScalars.contains(where: EngineGlyph.isMark)
        if marked && (!d.uncertain || d.carrier != original.count - 1 || mark(original) != "-") {
            return d.reading
        }
        if allLabeled || marked {
            if b == "-" || b == c { return d.reading }
            // The scorer backs off to the font. A repeated default kasra is
            // not independent evidence for changing a labeled case ending.
            if d.hasResolvedRole, d.carrier != nil, a == "ِ", b == a { return d.reading }
        }
        // Do not lose a genitive supported by both the font and the parser
        // just because another word in the window is unknown.
        if !d.uncertain, d.carrier == original.count - 1, d.role == "اسم مجرور" || d.role == "مضاف إليه",
           a == "ِ", c == a, b != a {
            return d.reading
        }
        let state = (d.uncertain ? "1" : "0") + (d.governor == nil ? "0" : "1")
        let suffix = Self.ordered(a + b + c)
        let group = a == c ? "same" : "different"
        for (label, key) in [(d.role, suffix), (d.role, group), (d.pos, suffix), (d.pos, group), ("*", suffix)] {
            let rule = label + "/" + state + "/" + key
            if let choice = rules[rule] {
                if b == "ِ" && !exceptions.contains(rule) { return ranked }
                return [prior, ranked, d.reading][choice]
            }
        }
        return ranked
    }
}
