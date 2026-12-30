import CryptoKit
import Foundation

/// Immutable, shared across editor jobs. The index contains only bundled source words.
/// Offsets in a report belong to the supplied string, never to its folded lookup keys.
enum ArabicWitness {
    struct Label: Decodable, Sendable {
        let ar: String
        let en: String
    }

    struct Note: Decodable, Sendable {
        enum Scope: String, Decodable, Sendable { case regular, poetic, fixed, disputed }
        let id: String
        let source, edition, rule, argument: Label
        let alternative: Label?
        let scope: Scope
        let reference: String
        let analysisReference: String?
        let analysisSource: Label?
        let text: String?
        /// Adjacent reporting language only. It is not part of the matn,
        /// is never a search anchor and cannot be copied as a reading.
        let reportingFormula: String?
        let locus: [Int]  // zero-based half-open word interval in the source
        let fullyMarked: Bool?
    }

    struct Passage: Sendable, Identifiable {
        let id: String
        let text: String
        let words: [Word]
        let note: Note?
        let isVerse: Bool
        var locus: NSRange? {
            guard let pair = note?.locus else { return nil }
            return Word.range(words, pair[0]..<pair[1])
        }
    }

    struct Disagreement: Sendable {
        let range: NSRange
        let typed, expected: String
    }

    struct Match: Sendable {
        let passage: Passage
        let inputRange, sourceRange: NSRange
        let inputLocus: NSRange?
        let complete, embedded, folded, punctuated, competing: Bool
        let conflicts: [Disagreement]
        var reportingRange: NSRange?

        var confirmed: Bool {
            complete && !folded && !punctuated && !competing && conflicts.isEmpty
                && passage.words.count >= 4
        }
    }

    struct Report: Sendable {
        let matches: [Match]
        let rules: [Passage]
        let hasNotes, hasQuran, truncated: Bool
        let protectedWords: [Int: String]
        // An exact supplied reading can remain literal even when its source
        // is ambiguous. It grants neither attribution nor new vowel marks.
        let verbatimVerse: Bool

        // Retain only the in-memory revision already held by the sheet.
        // Swift String equality can erase a change in combining-mark order.
        fileprivate let original: String

        /// An explicit editor choice is distinct from source confirmation.
        /// Apply all or none of the aligned words as one undoable operation.
        func preview(_ index: Int, for text: String, preserving prior: [Int: String]) -> [Int: String]? {
            guard !truncated, protectedWords.isEmpty, !verbatimVerse, matches.indices.contains(index),
                  original.utf8.elementsEqual(text.utf8) else { return nil }
            let match = matches[index]
            guard !match.folded, !match.punctuated, match.conflicts.isEmpty,
                  match.passage.isVerse || match.passage.note?.fullyMarked == true,
                  let inputRange = Range(match.inputRange, in: original),
                  let sourceRange = Range(match.sourceRange, in: match.passage.text) else { return nil }
            let words = Word.scan(String(original[inputRange]))
            let reference = Word.scan(String(match.passage.text[sourceRange]))
            guard !words.isEmpty, words.count == reference.count else { return nil }
            var result = prior
            var changed = false
            for (typed, expected) in zip(words, reference) {
                let id = match.inputRange.location + typed.range.location
                guard typed.raw.utf16.count <= 128,
                      let reading = typed.completing(from: expected, strict: true),
                      let rendered = ArabicMarks.merge(typed.raw, reading, carrier: nil),
                      rendered.full.utf8.elementsEqual(reading.utf8) else { return nil }
                if let accepted = prior[id] {
                    guard accepted.utf8.elementsEqual(reading.utf8) else { return nil }
                } else {
                    result[id] = reading
                    changed = changed || !typed.raw.utf8.elementsEqual(reading.utf8)
                }
            }
            return changed ? result : nil
        }
    }

    static let shared = Index(
        notes: resource("Witnesses", "json", limit: 256_000),
        verses: resource("tanzil-plain", "txt", limit: 2_000_000)
    )

    static func protectedReadings(in text: String) -> [Int: String] {
        shared.lookup(text).protectedWords
    }

    private static func resource(_ name: String, _ ext: String, limit: Int) -> Data? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size <= limit else { return nil }
        return try? Data(contentsOf: url, options: .mappedIfSafe)
    }

    /// Broader orthographic matching belongs in search, never in the
    /// decision to supply the exact reading of a source.
    static func matches(_ query: String, in text: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return true }
        let wanted = Word.scan(term).map(\.key)
        if wanted.isEmpty || term.unicodeScalars.contains(where: {
            CharacterSet.alphanumerics.contains($0) && !(0x621...0x65f).contains($0.value) && $0.value != 0x671
        }) {
            return text.range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        let haystack = Word.scan(text).map(\.key)
        guard wanted.count <= haystack.count else { return false }
        return (0...(haystack.count-wanted.count)).contains {
            haystack[$0..<($0+wanted.count)].elementsEqual(wanted)
        }
    }

    struct Word: Sendable {
        let raw, bare, key: String
        let range: NSRange

        static func range(_ words: [Word], _ span: Range<Int>) -> NSRange {
            NSUnionRange(words[span.lowerBound].range, words[span.upperBound - 1].range)
        }

        static func isMark(_ scalar: Unicode.Scalar) -> Bool {
            (0x064B...0x0652).contains(scalar.value) || scalar.value == 0x0670
        }

        static func scan(_ text: String) -> [Word] {
            var words: [Word] = []
            var raw = "", bare = "", key = ""
            var offset = 0
            func finish() {
                if !bare.isEmpty {
                    words.append(Word(raw: raw, bare: bare, key: key,
                                      range: NSRange(location: offset - raw.utf16.count, length: raw.utf16.count)))
                }
                raw = ""
                bare = ""
                key = ""
            }
            for s in text.unicodeScalars {
                switch s.value {
                case 0x621...0x63A, 0x641...0x64A, 0x671:
                    raw.unicodeScalars.append(s)
                    bare.unicodeScalars.append(s)
                    switch s {
                    case "أ", "إ", "آ", "ٱ": key.append("ا")
                    case "ة": key.append("ه")
                    case "ى": key.append("ي")
                    default: key.unicodeScalars.append(s)
                    }
                case 0x640, 0x64B...0x652, 0x670:
                    raw.unicodeScalars.append(s)
                    if s.value == 0x640 { bare.unicodeScalars.append(s) }
                default: finish()
                }
                offset += s.utf16.count
            }
            finish()
            return words
        }

        /// Check the supplied marks as a multiset at each base. Leave their exact
        /// scalar order in place and append only the missing compatible marks.
        func completing(from other: Word, strict: Bool) -> String? {
            guard bare.utf8.elementsEqual(other.bare.utf8) else { return nil }
            if raw.utf8.elementsEqual(bare.utf8) { return other.raw }
            let typed = Array(raw.unicodeScalars)
            let reference = Array(other.raw.unicodeScalars)
            var i = 0, j = 0
            var result = ""
            while i < typed.count && j < reference.count {
                guard !Self.isMark(typed[i]), typed[i] == reference[j] else { return nil }
                result.unicodeScalars.append(typed[i])
                i += 1
                j += 1
                let start = j
                while j < reference.count && Self.isMark(reference[j]) { j += 1 }
                var missing = Array(reference[start..<j])
                while i < typed.count && Self.isMark(typed[i]) {
                    let mark = typed[i]
                    if let position = missing.firstIndex(of: mark) {
                        missing.remove(at: position)
                    } else if strict || reference[start..<j].contains(where: { Self.slot($0) == Self.slot(mark) }) {
                        return nil
                    }
                    result.unicodeScalars.append(mark)
                    i += 1
                }
                result.unicodeScalars.append(contentsOf: missing)
            }
            return i == typed.count && j == reference.count ? result : nil
        }

        private static func slot(_ mark: Unicode.Scalar) -> UInt32 {
            switch mark.value {
            case 0x651, 0x670: return mark.value
            default: return 0
            }
        }
    }

    struct Index: Sendable {
        private struct Pack: Decodable {
            let version: Int
            let entries: [Note]
        }

        private struct Anchor: Sendable {
            let passage, word: Int
        }

        private static let packSHA = "09ff92a2dfe4ca6553dc1988382aeb1b23f39417e59f49f048a22f6022d83fca"
        private static let verseSHA = "1879cf5a4271e0d0c6da082b071ef81eb5b51ce7f6f31e21ff3e6ff5da7bed6d"
        private let passages: [Passage]
        private let versePositions: [String: Int]

        /// Resolve an explicit reference independently of prediction or ranked search.
        func verse(chapter: Int, number: Int) -> Passage? {
            guard let i = versePositions["\(chapter):\(number)"] else { return nil }
            return passages[i]
        }
        func illustration(_ id: String) -> Passage? {
            rules.first { $0.id == id }
        }
        private let anchors: [String: [Anchor]]
        private let rules: [Passage]
        private let hasQuran, hasNotes: Bool

        init(notes: Data?, verses: Data?) {
            let rows = Self.verifiedVerses(verses)
            let entries = Self.verifiedNotes(notes, verses: rows)
            hasQuran = !rows.isEmpty
            hasNotes = !entries.isEmpty
            var sources: [Passage] = []
            let byVerse = Dictionary(uniqueKeysWithValues: entries.filter { $0.text == nil }.map { ($0.id, $0) })
            for row in rows {
                let note = byVerse[row.id]
                sources.append(Passage(id: row.id, text: row.text, words: row.words, note: note, isVerse: true))
            }
            for entry in entries {
                guard let text = entry.text else { continue }
                sources.append(Passage(id: entry.id, text: text, words: Word.scan(text), note: entry, isVerse: false))
            }
            passages = sources
            versePositions = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) })
            rules = sources.filter { $0.note != nil }
            var index: [String: [Anchor]] = [:]
            for (p, source) in sources.enumerated() {
                for i in source.words.indices {
                    if source.words.count > 1 && i == source.words.count - 1 { break }
                    let key = Self.key(source.words, i)
                    index[key, default: []].append(Anchor(passage: p, word: i))
                }
            }
            anchors = index
        }

        private static func key(_ words: [Word], _ i: Int) -> String {
            i + 1 < words.count ? words[i].key + " " + words[i + 1].key : words[i].key
        }

        private static func digest(_ bytes: Data) -> String {
            SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        }

        private static func verifiedNotes(_ data: Data?, verses: [Passage]) -> [Note] {
            guard let data, digest(data) == packSHA,
                  let pack = try? JSONDecoder().decode(Pack.self, from: data),
                  pack.version == 1, !pack.entries.isEmpty,
                  Set(pack.entries.map(\.id)).count == pack.entries.count else { return [] }
            for note in pack.entries {
                if note.text == nil && verses.isEmpty { continue }
                let count = note.text.map { Word.scan($0).count }
                    ?? verses.first { $0.id == note.id }?.words.count ?? 0
                guard note.locus.count == 2, note.locus[0] >= 0,
                      note.locus[0] < note.locus[1], note.locus[1] <= count else { return [] }
            }
            return pack.entries
        }

        // Same numbered-LF digest and heading policy as scripts/train_context.py.
        // Keep the original resource intact. Passage offsets exclude unnumbered headings.
        private static func verifiedVerses(_ data: Data?) -> [Passage] {
            guard let data, let string = String(data: data, encoding: .utf8) else { return [] }
            let body = string.first == "\u{FEFF}" ? string.dropFirst() : string[...]
            let lines = body.split(whereSeparator: \.isNewline).filter { $0.first?.isNumber == true }
            guard lines.count == 6_236, digest(Data(lines.joined(separator: "\n").utf8)) == verseSHA else { return [] }
            var rows: [Passage] = []
            var count = 0
            for line in lines {
                let fields = line.split(separator: "|")
                guard fields.count == 3 else { return [] }
                var text = String(fields[2])
                if fields[1] == "1", fields[0] != "1", fields[0] != "9" {
                    guard let heading = rows.first?.text, text.hasPrefix(heading + " ") else { return [] }
                    text = String(text.dropFirst(heading.count + 1))
                }
                let words = Word.scan(text)
                count += words.count
                rows.append(Passage(id: "\(fields[0]):\(fields[1])", text: text,
                                    words: words, note: nil, isVerse: true))
            }
            return count == 77_800 ? rows : []
        }

        private struct Alignment {
            let input, source: Range<Int>
            let passage: Int
        }

        private static func reportingRange(before index: Int, formula: String,
                                           words: [Word], text: NSString) -> NSRange? {
            let expected = Word.scan(formula)
            guard !expected.isEmpty, index >= expected.count, words.indices.contains(index) else { return nil }
            let start = index - expected.count
            for i in start..<index {
                guard words[i].bare.utf8.elementsEqual(expected[i-start].bare.utf8) else { return nil }
                let lower = NSMaxRange(words[i].range)
                let gap = text.substring(with: NSRange(location: lower, length: words[i+1].range.location - lower))
                let permitted = i == index-1 ? " \t\u{a0}،,:«“\"" : " \t\u{a0}،,"
                guard !gap.isEmpty, gap.allSatisfy({ permitted.contains($0) }) else { return nil }
            }
            return Word.range(words, start..<index)
        }

        func lookup(_ text: String) -> Report {
            var verbatimVerse = false
            func report(_ matches: [Match] = [], _ readings: [Int: String] = [:], truncated: Bool = false) -> Report {
                Report(matches: matches, rules: rules, hasNotes: hasNotes, hasQuran: hasQuran,
                       truncated: truncated, protectedWords: truncated ? [:] : readings,
                       verbatimVerse: !truncated && verbatimVerse, original: text)
            }
            // Match before sentence windowing so a citation cannot disappear at
            // an editor seam. Bound individual tokens and total matching work.
            guard ArabicAnalysis.acceptsLength(text) else { return report(truncated: true) }
            let words = Word.scan(text)
            guard !words.contains(where: { $0.range.length > 4_096 }) else { return report(truncated: true) }
            guard !words.isEmpty else { return report() }
            let original = text as NSString
            // An Arabic run adjoining another script, a digit or an unsupported
            // combining mark is not a complete word at that edge.
            let boundaries = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
            func isBoundary(_ offset: Int) -> Bool {
                if offset < 0 || offset >= original.length { return true }
                let neighbor = original.rangeOfComposedCharacterSequence(at: offset)
                guard let scalar = original.substring(with: neighbor).unicodeScalars.first else { return false }
                return boundaries.contains(scalar)
            }
            var gaps: [String] = []
            for i in words.indices.dropFirst() {
                let start = NSMaxRange(words[i - 1].range)
                let gap = original.substring(with: NSRange(location: start, length: words[i].range.location - start))
                gaps.append(gap.filter { !$0.isWhitespace })
            }
            // Do not jump over non-Arabic text, markup, sentence breaks or invisible controls.
            // A comma inside a possible citation is checked against that edition below.
            let join = gaps.map { $0.isEmpty || $0 == "،" || $0 == "," }
            var candidates: [Alignment] = []
            var frequency: [Range<Int>: Int] = [:]
            var budget = min(500_000, max(40_000, words.count * 50))
            var truncated = false
            scan: for i in words.indices {
                if Task.isCancelled { return report(truncated: true) }
                guard words.count == 1 || (i < join.count && join[i]) else { continue }
                guard let starts = anchors[Self.key(words, i)] else { continue }
                for anchor in starts {
                    budget -= 1
                    if budget < 0 || candidates.count >= 512 {
                        truncated = true
                        break scan
                    }
                    let source = passages[anchor.passage].words
                    let j = anchor.word
                    // Report the maximal contiguous run for each source alignment. Other
                    // sources, including quotations nested in a longer report, stay visible.
                    if i > 0 && j > 0 && join[i - 1] && words[i - 1].key == source[j - 1].key { continue }
                    var n = 1
                    while i + n < words.count && j + n < source.count && join[i + n - 1]
                            && words[i + n].key == source[j + n].key {
                        n += 1
                        budget -= 1
                    }
                    guard n >= 3 || n == source.count || n == words.count else { continue }
                    guard isBoundary(words[i].range.location - 1),
                          isBoundary(NSMaxRange(words[i + n - 1].range)) else { continue }
                    let span = i..<(i + n)
                    candidates.append(Alignment(input: span, source: j..<(j + n), passage: anchor.passage))
                    frequency[span, default: 0] += 1
                }
            }
            candidates.sort {
                if $0.input.lowerBound != $1.input.lowerBound { return $0.input.lowerBound < $1.input.lowerBound }
                if $0.input.count != $1.input.count { return $0.input.count > $1.input.count }
                if $0.passage != $1.passage { return $0.passage < $1.passage }
                return $0.source.lowerBound < $1.source.lowerBound
            }
            var matches: [Match] = []
            var protected: [Int: String] = [:]
            for candidate in candidates {
                let source = passages[candidate.passage]
                let input = candidate.input, span = candidate.source
                let inputRange = Word.range(words, input)
                let sourceRange = Word.range(source.words, span)
                let complete = span.count == source.words.count
                let embedded = input.count != words.count || !Self.isolated(original, inputRange)
                if complete && !embedded && source.isVerse &&
                    original.substring(with: inputRange).utf8.elementsEqual(source.text.utf8) {
                    verbatimVerse = true
                }
                let competing = frequency[input, default: 0] > 1
                let strict = source.isVerse || source.note?.fullyMarked == true
                var folded = false, punctuated = false
                var conflicts: [Disagreement] = []
                var aligned: [Int: String] = [:]
                for (i, j) in zip(input, span) {
                    let typed = words[i], expected = source.words[j]
                    if i > input.lowerBound && !gaps[i - 1].isEmpty {
                        let start = NSMaxRange(source.words[j - 1].range)
                        let gap = NSRange(location: start, length: expected.range.location - start)
                        if (source.text as NSString).substring(with: gap).filter({ !$0.isWhitespace }) != gaps[i - 1] {
                            punctuated = true
                        }
                    }
                    if !typed.bare.utf8.elementsEqual(expected.bare.utf8) {
                        folded = true
                    } else if let marked = typed.completing(from: expected, strict: strict) {
                        if strict {
                            aligned[typed.range.location] = marked
                        }
                    } else {
                        conflicts.append(Disagreement(range: typed.range, typed: typed.raw, expected: expected.raw))
                    }
                }
                var locus: NSRange?
                if let pair = source.note?.locus, pair[0] >= span.lowerBound, pair[1] <= span.upperBound {
                    let shift = input.lowerBound - span.lowerBound
                    locus = Word.range(words, (pair[0] + shift)..<(pair[1] + shift))
                }
                var match = Match(passage: source, inputRange: inputRange, sourceRange: sourceRange,
                                  inputLocus: locus, complete: complete, embedded: embedded, folded: folded,
                                  punctuated: punctuated, competing: competing, conflicts: conflicts)
                if !truncated, complete, !folded, !punctuated, !competing, conflicts.isEmpty,
                   let formula = source.note?.reportingFormula {
                    match.reportingRange = Self.reportingRange(before: input.lowerBound, formula: formula,
                                                               words: words, text: original)
                }
                matches.append(match)
                // Only a unique, isolated whole passage with a pinned reading can
                // influence output. Editorial examples and incomplete lines never do.
                if strict && match.confirmed && !embedded {
                    protected = aligned
                }
            }
            return report(matches, protected, truncated: truncated)
        }

        private static func isolated(_ text: NSString, _ range: NSRange) -> Bool {
            let before = text.substring(to: range.location).trimmingCharacters(in: .whitespacesAndNewlines)
            let after = text.substring(from: NSMaxRange(range)).trimmingCharacters(in: .whitespacesAndNewlines)
            switch (before, after) {
            case ("", ""), ("«", "»"), ("﴿", "﴾"), ("“", "”"), ("\"", "\""): return true
            default: return false
            }
        }
    }
}
