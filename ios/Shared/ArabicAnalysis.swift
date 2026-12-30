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
        var carrierCluster: String? {
            guard !conflict, let i = decision.carrier, let units = ArabicMarks.units(full),
                  units.indices.contains(i) else { return nil }
            return String(String.UnicodeScalarView(units[i]))
        }
        var finalCluster: String? {
            guard let last = ArabicMarks.units(full)?.last else { return nil }
            return String(String.UnicodeScalarView(last))
        }
        /// These IDs illustrate the construction. They carry no authority
        /// over the wording of a user's passage and never supply predictions.
        var illustrations: [ArabicWitness.Passage] {
            guard !protected && !conflict && decision.hasResolvedRole else { return [] }
            let d = decision
            let bare = String(full.unicodeScalars.filter { !EngineGlyph.isMark($0) })
            let ids: [String]
            if !d.illustrationIDs.isEmpty {
                ids = d.illustrationIDs
            } else if d.state == "مجرور لفظًا منصوب محلًّا" && d.role == "خبر ما" {
                ids = ["ibn.athir.ba"]
            } else if d.role == "ما الحجازية" || d.role == "اسم ما" || d.role == "خبر ما" {
                ids = d.role == "خبر ما" && d.sign.contains("الكسرة") ? ["58:2"] : ["12:31"]
            } else if d.role == "أداة حصر" && bare == "إلا" {
                ids = ["3:144", "54:50"]
            } else if d.role == "مفعول به مقدم" && d.pos == "ضمير منفصل" {
                ids = ["1:5"]
            } else if d.role == "محذَّر منه" || d.role == "ضمير التحذير" {
                ids = ["hisham.warning"]
            } else if d.pos.hasPrefix("فعل مضارع") && d.sign.contains("المقدرة") && bare.hasSuffix("ى") {
                ids = d.state == "منصوب" ? ["2:120", "jawjari.alif"] : ["jawjari.alif"]
            } else if d.pos.hasPrefix("اسم") && d.sign.contains("المقدرة") && bare.hasSuffix("ي")
                        && d.cuts.last != bare.count - 1 {
                ids = ["jawjari.defective"]
            } else if (d.role == "فعل التعجب" && d.pattern == "أَفْعِلْ") || d.state == "مجرور لفظًا مرفوع محلًّا" {
                ids = ["19:38"]
            } else if d.role == "توكيد معنوي" {
                ids = ["15:30"]
            } else if d.role == "أسلوب مدح" && bare == "نعم" {
                ids = ["38:30"]
            } else if d.role == "أسلوب ذم" && bare == "بئس" {
                ids = ["18:29"]
            } else if d.role == "كم الخبرية" {
                ids = ["2:249"]
            } else if d.role == "تابع المنادى" || (d.role == "منادى" && ["أيها", "أيتها"].contains(bare)) {
                ids = ["2:21"]
            } else if d.role == "مستثنى" && !["غير", "سوى"].contains(bare) {
                ids = ["7:11"]
            } else if d.role == "اسم شرط جازم" {
                ids = ["99:7"]
            } else if d.role == "فعل ناسخ" && d.state == "مجزوم" {
                ids = ["98:1"]
            } else if d.role == "نائب فاعل" || d.role == "حال" {
                ids = ["4:28"]
            } else if d.role == "ما التعجبية" || d.role == "فعل التعجب" {
                ids = ["mubarrad.exclamation"]
            } else if d.role == "اسم لا" || d.role == "لا النافية للجنس" {
                ids = ["2:2"]
            } else if d.sign == "حذف النون" && d.state == "منصوب" {
                ids = ["3:92"]
            } else if d.state == "مجزوم" && d.sign.contains("السكون") {
                ids = ["112:3"]
            } else if d.state == "مجرور" && (d.sign.contains("الفتحة") || bare == "أحسن") {
                ids = ["4:86", "95:4"]
            } else if d.state == "منصوب" && d.sign.contains("الكسرة") {
                ids = ["2:25"]
            } else if d.role == "تمييز" && d.reason.contains("العدد") {
                ids = ["12:4"]
            } else if d.role == "اسم إن" {
                ids = ["94:6"]
            } else if d.sign == "الواو" && bare.hasSuffix("ون") {
                ids = ["49:10"]
            } else if d.state == "منصوب" && d.sign == "الياء" && bare.hasSuffix("ين")
                        && full.last?.unicodeScalars.contains("ِ") == true {
                ids = ["55:19"]
            } else if ["الواو", "الألف", "الياء"].contains(d.sign)
                        && ["أب", "أخ", "حم", "ذو", "ذا", "ذي"].contains(where: { bare.hasPrefix($0) }) {
                ids = ["12:8"]
            } else {
                return []
            }
            return ids.compactMap { ArabicWitness.shared.illustration($0) }
        }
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
    func keyboardForms(for text: String, scorer: ArabicScorer? = nil, predictor: ArabicSentence? = nil) -> VocalizedForms? {
        guard text.utf16.prefix(Self.maximumUTF16Length + 1).count <= Self.maximumUTF16Length else { return nil }
        return analyze(text, keyboard: true, scorer: scorer, sentence: predictor)?.forms
    }

    func analyze(_ text: String, choices: [Int: String] = [:], keyboard: Bool = false,
                 scorer: ArabicScorer? = nil, sentence: ArabicSentence? = nil,
                 selection: ArabicSelection? = nil, syntax: ArabicSyntax? = nil,
                 observe: ((ArabicSelection.Evidence) -> Void)? = nil) -> ArabicAnalysis? {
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
                // The extension uses only the dedicated prefix model and
                // only for the pending word, never accepted history.
                let proposals: [ArabicSentence.Reading?]?
                let eligible = keyboard ? range.upperBound == spans.count && stop == end
                                        : evidence?.verbatimVerse != true && references.isEmpty && !bounded.isEmpty
                if let sentence, sentence.keyboardOnly == keyboard, eligible {
                    guard let predictions = sentence.predict(bounded) else { return nil }
                    proposals = predictions
                } else {
                    proposals = nil
                }
                var mean = 0
                if let proposals, selection != nil || observe != nil {
                    let values = proposals.compactMap { $0?.probabilities.last }
                    mean = Int((1000 * values.reduce(0, +) / Float(max(values.count, 1))).rounded())
                }
                var hints: [ArabicSyntax.Hint?]?
                if !keyboard, let syntax, bounded.count > 1, references.isEmpty, evidence?.verbatimVerse != true {
                    guard let predictions = syntax.predict(bounded) else { return nil }
                    hints = predictions
                }
                let parsed = ArabicGrammar.analyze(bounded, baseline: ranked.count == bounded.count ? ranked : baseline, pending: keyboard && range.upperBound == spans.count)
                guard parsed.count == context.count else { return nil }
                let delimiter = end < spans.count ? spans[end].prefix : trailing
                let inflected = ArabicInflection.refine(bounded, decisions: parsed)
                let disambiguated = ArabicSenses.refine(bounded, decisions: inflected)
                let contextual = ArabicNumbers.refine(bounded, decisions: disambiguated)
                let construction = clipped ? nil : ArabicConstruction.analyze(bounded, prior: contextual, delimiter: delimiter)
                let decisions = construction ?? contextual
                let useSelector = scorer != nil && !keyboard && ranked.count == context.count
                let allLabeled = decisions.allSatisfy(\.hasResolvedRole)
                // With an explicitly vocalized predicate, keep its subject and
                // object as one analysis. An unresolved order may be reviewed,
                // but separate spelling votes must not produce two genitives.
                let subjects = Set(decisions.filter { $0.role == "فاعل" }.compactMap(\.governor))
                let objects = Set(decisions.filter { $0.role.hasPrefix("مفعول به") }.compactMap(\.governor))
                let paired = subjects.intersection(objects).filter { j in
                    bounded.indices.contains(j) && decisions[j].pos.hasPrefix("فعل")
                        && bounded[j].unicodeScalars.contains(where: ArabicMarks.short)
                }
                for index in cursor..<stop {
                    let i = index - range.lowerBound
                    let span = context[i]
                    let original = span.word
                    var decision = decisions[i]
                    let locked = references[span.id]
                    let override = choices[span.id]
                    let selected: String
                    let changedAnalysis = parsed[i].reading != decision.reading || parsed[i].role != decision.role
                        || parsed[i].carrier != decision.carrier || parsed[i].sign != decision.sign
                    // An uncertain neighbour cannot undo a supported passive
                    // argument, a letter sign or a governing particle's mood.
                    let head = decision.governor.flatMap { decisions.indices.contains($0) ? decisions[$0] : nil }
                    let directed = head?.role == "لا الناهية" || decision.role == "لا الناهية"
                    let pairedArgument = decision.governor.map { paired.contains($0) } == true
                        && (decision.role == "فاعل" || decision.role.hasPrefix("مفعول به"))
                    let constrained = decision.linkedReading || directed || pairedArgument || (!decision.uncertain && (
                        (decision.role == "نائب فاعل" && head?.pos.contains("للمجهول") == true)
                        || ["الألف", "الواو", "الياء"].contains(decision.sign)
                        || (decision.state == "مجرور" && decision.sign.contains("الفتحة"))
                        || decision.pos == "فعل أمر" || head?.pos == "فعل أمر"
                        || (decision.pos.hasPrefix("فعل مضارع") && decision.governor != nil)
                        || (decision.role == "تمييز" && decision.carrier != nil)))
                    if changedAnalysis || constrained {
                        selected = decision.reading
                    } else if useSelector, !bounded[i].isEmpty, let policy = ReadingPolicy.bundled {
                        selected = policy.select(decision, original: original, prior: baseline[i],
                                                 ranked: ranked[i], allLabeled: allLabeled)
                    } else if useSelector && !allLabeled && !original.unicodeScalars.contains(where: EngineGlyph.isMark) {
                        selected = ranked[i]
                    } else {
                        selected = decision.reading
                    }
                    let proposal = proposals?[i]
                    let allowSentence = !changedAnalysis && !constrained &&
                        (keyboard || bounded.count > 1 || (!decision.hasResolvedRole && decision.alternatives.isEmpty))
                    var proposed: String?
                    if allowSentence, let proposal, locked == nil, override == nil {
                        if (selection != nil || observe != nil),
                           let comparison = ArabicSelection.compare(offset: span.id, raw: original, local: selected,
                               sentence: proposal, font: baseline[i], scored: ranked[i], decision: decision,
                               index: i, count: bounded.count, allLabeled: allLabeled, mean: mean) {
                            observe?(comparison)
                            if let selection, !(allLabeled && bounded.count <= 6 && !decision.uncertain) {
                                proposed = selection.useSentence(comparison.features) ? proposal.full : selected
                            }
                        }
                        if proposed == nil {
                            let constrainedByContext = decision.governor.map { j -> Bool in
                                guard bounded.indices.contains(j) else { return true }
                                let cue = bounded[j]
                                if cue.unicodeScalars.contains(where: EngineGlyph.isMark) { return true }
                                if decision.role == "اسم مجرور",
                                   ["في", "على", "إلى", "عن", "منذ"].contains(cue),
                                   decision.carrier == original.count - 1 {
                                    let ending = proposal.full.last?.unicodeScalars.first(where: ArabicMarks.short)
                                    return ending != "ِ" && ending != "ٍ"
                                }
                                return false
                            } ?? false
                            proposed = proposal.select(local: selected, decision: decision, words: bounded.count,
                                                       allLabeled: allLabeled, pending: keyboard,
                                                       fixedContext: constrainedByContext ||
                                                          original.unicodeScalars.contains(where: EngineGlyph.isMark))
                        }
                    }
                    let chosen = locked ?? override ?? (evidence?.verbatimVerse == true ? original : proposed ?? selected)
                    if let hints, allowSentence, locked == nil, override == nil, !allLabeled || bounded.count > 6 {
                        decision = ArabicSyntax.refine(decision, reading: chosen, index: i, words: bounded,
                                                       hints: hints, preceding: words)
                    }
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
                        var fallback = decision.linkedReading ? [] : [decision.reading, baseline[i]]
                        if allowSentence, let proposal {
                            if chosen != selected { fallback.append(selected) }
                            if let next = proposal.next {
                                if proposed == proposal.full { fallback.append(next) }
                                if proposed == next { fallback.append(proposal.full) }
                            }
                        }
                        for alternative in decision.alternatives + fallback {
                            guard let value = ArabicMarks.merge(original, alternative, carrier: decision.carrier)?.full,
                                  value != result.full, value != original, !alternatives.contains(value) else { continue }
                            alternatives.append(value)
                        }
                    }
                    let governor = decision.governor.flatMap { context.indices.contains($0) ? context[$0].id : nil }
                    let incompatible = ArabicMarks.merge(result.full, decision.reading, carrier: nil) == nil
                        || (chosen != decision.reading && result.full != decision.reading && decision.carrier != nil)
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
