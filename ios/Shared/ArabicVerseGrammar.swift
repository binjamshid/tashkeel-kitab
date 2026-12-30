import CryptoKit
import Foundation

/// A cited analysis of the numbered edition, never an inference provider.
/// No reading, spelling, offset or ranking is taken from this label index.
struct ArabicVerseGrammar: Sendable {
    struct Part: Decodable, Sendable {
        let part, morph, role, mode, sign, form, construct, phrase, function: String
        var labels: [String] { [part, morph, role, mode, sign, form, construct, phrase, function] }

        var title: String {
            if !role.isEmpty && role != "NON_INFLECT" { return role }
            if !morph.isEmpty { return morph }
            return role.isEmpty ? part : role
        }

        /// The source sometimes couples a status and a marker that need
        /// interpretation. Do not silently repair them or assert agreement.
        var needsReview: Bool { needsMarkerReview || needsRoleReview }

        /// A position, a surface case and alternate analyses can differ.
        /// Only flag overt case labels on a declinable source component.
        var needsRoleReview: Bool {
            guard form == "DECLN", ["NOMINATIVE", "ACCUSATIVE", "GENITIVE"].contains(mode) else { return false }
            switch role {
            case "AGNT", "PASS_SUBJ": return mode != "NOMINATIVE"
            case "OBJ", "COGN", "PURP", "CIRCUM", "COMIT", "ACC_SPECIF": return mode != "ACCUSATIVE"
            case "PREP_OBJ", "GEN_CONS": return mode != "GENITIVE"
            default: return false
            }
        }

        var needsMarkerReview: Bool {
            guard form == "DECLN" else { return false }
            switch mode {
            case "NOMINATIVE": return !["DHAMMA", "IMP_DHAMMA", "WAW", "ALIF"].contains(sign)
            case "ACCUSATIVE": return !["FATHA", "IMP_FATHA", "ALIF", "YAA", "KASRA"].contains(sign)
            case "GENITIVE": return !["KASRA", "IMP_KASRA", "YAA", "FATHA_DIPTOTE"].contains(sign)
            case "IND": return !["DHAMMA", "IMP_DHAMMA", "NUN"].contains(sign)
            case "SUBJUNCTIVE": return !["FATHA", "IMP_FATHA", "DEL_NUN"].contains(sign)
            case "JUSSIVE": return !["SUKUN", "DEL_NUN", "DEL_VOWEL"].contains(sign)
            default: return true
            }
        }
    }

    struct Word: Sendable {
        let verseID: String
        let position: Int
        let sourceID: Int
        let parts: [Part]
        var primary: Part { parts.first(where: { $0.part == "Stem" }) ?? parts[0] }
        var sharedSource: Bool { [3305, 22734, 32745].contains(sourceID) }
    }

    private struct Pack: Decodable, Sendable {
        let version: Int
        let edition, dataset: String
        let parts: [Part]
        let entries: [[Int]]
        let verses: [String: [Int]]
        let glossary: [String: ArabicWitness.Label]
    }

    private static let referenceSHA = "c0dfa96503b8e6b6787914b446d4105c873a35531f8da1dcd91b8448dbadd78d"
    private static let noticeSHA = "2d2e9921a184d9cc0caafbdc4ca9ea7c3a3c26280852cf64eeca0a0ac9ed6fd4"
    private static let sourceSHA = "777d0cc8f24f4c17d07ad83a522056fe7ebd5c83dbbae86161f1fdc95aaca900"
    private let pack: Pack

    static let bundled = ArabicVerseGrammar(data: load("VerseGrammar", "json", maximum: 1_500_000),
                                           credit: load("MASAQ-LICENSE", "txt", maximum: 8_192))

    private static func load(_ name: String, _ ext: String, maximum: Int) -> Data? {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext),
              let attrs = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
              attrs.isRegularFile == true, attrs.isSymbolicLink != true,
              let size = attrs.fileSize, size > 0, size <= maximum,
              let bytes = try? Data(contentsOf: url), bytes.count == size else { return nil }
        return bytes
    }

    init?(data: Data?, credit: Data?) {
        func sha(_ raw: Data) -> String { SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined() }
        guard let data, let credit, sha(data) == Self.referenceSHA, sha(credit) == Self.noticeSHA,
              let pack = try? JSONDecoder().decode(Pack.self, from: data), pack.version == 1,
              pack.edition == ArabicWitness.Index.verseSHA, pack.dataset == Self.sourceSHA,
              pack.verses.count == 6236, pack.verses.values.reduce(0, { $0 + $1.count }) == 155_600,
              pack.entries.first?.isEmpty == true,
              pack.entries.dropFirst().allSatisfy({ !$0.isEmpty && $0.count <= 8 && $0.allSatisfy(pack.parts.indices.contains) }),
              pack.parts.allSatisfy({ $0.labels.allSatisfy { $0.isEmpty || pack.glossary[$0] != nil } })
        else { return nil }
        self.pack = pack
    }

    func label(_ code: String) -> ArabicWitness.Label? { pack.glossary[code] }

    /// Only the exact pinned verse can be used for direct, numbered browsing.
    /// Zero pairs represent a withheld position, never a shift to a neighbour.
    func words(in verse: ArabicWitness.Passage) -> [Word?]? {
        let locator = verse.id.split(separator: ":")
        guard verse.isVerse, locator.count == 2, let chapter = Int(locator[0]), let number = Int(locator[1]),
              let original = ArabicWitness.shared.verse(chapter: chapter, number: number),
              original.text.utf8.elementsEqual(verse.text.utf8), original.words.count == verse.words.count,
              let row = pack.verses[verse.id], row.count == verse.words.count * 2 else { return nil }
        var result = [Word?]()
        for i in original.words.indices {
            guard original.words[i].range == verse.words[i].range,
                  original.words[i].raw.utf8.elementsEqual(verse.words[i].raw.utf8) else { return nil }
            let sourceID = row[2*i], entry = row[2*i+1]
            if entry == 0 && sourceID == 0 {
                result.append(nil)
                continue
            }
            guard sourceID > 0, entry > 0, pack.entries.indices.contains(entry) else { return nil }
            result.append(Word(verseID: verse.id, position: i, sourceID: sourceID,
                               parts: pack.entries[entry].map { pack.parts[$0] }))
        }
        return result
    }

    /// Join using the exact original occurrences. Repeated words have separate
    /// records. A selected fragment can never promote itself to a citation.
    func entries(in analysis: ArabicAnalysis) -> [Int: Word]? {
        guard let verse = analysis.protectedVerse, let entries = words(in: verse),
              entries.count == analysis.words.count else { return nil }
        var result = [Int: Word]()
        for i in analysis.words.indices {
            let word = analysis.words[i]
            guard word.protected, result[word.id] == nil,
                  let typed = ArabicWitness.Word.scan(word.source).first,
                  typed.raw.utf8.elementsEqual(word.source.utf8),
                  typed.completing(from: verse.words[i], strict: true)?.utf8.elementsEqual(word.full.utf8) == true
            else { return nil }
            result[word.id] = entries[i]
        }
        return result
    }
}

extension ArabicVerseGrammar {
    enum Field: String, CaseIterable, Sendable {
        case role, mode, sign, part, morph, form, construct, phrase, function

        func value(in p: Part) -> String {
            switch self {
            case .role: return p.role
            case .mode: return p.mode
            case .sign: return p.sign
            case .part: return p.part
            case .morph: return p.morph
            case .form: return p.form
            case .construct: return p.construct
            case .phrase: return p.phrase
            case .function: return p.function
            }
        }
    }

    enum Review: String, CaseIterable, Sendable {
        case all, role, marker
        func accepts(_ part: Part) -> Bool {
            switch self {
            case .all: return true
            case .role: return part.needsRoleReview
            case .marker: return part.needsMarkerReview
            }
        }
    }

    struct Query: Equatable, Sendable {
        var filters: [Field: String] = [:]
        var word = ""
        var review: Review = .all
    }

    struct Match: Identifiable, Sendable {
        let passage: ArabicWitness.Passage
        let entry: Word
        let segments: [Int]
        // The source can group two printed words under one source ID.
        var id: String { "\(entry.verseID):\(entry.position+1)" }
    }

    struct Page: Sendable {
        let total, segmentCount: Int
        let rows: [Match]
    }

    enum SearchError: Error { case word, filter, unavailable, page }

    func codes(for field: Field) -> [String] {
        Set(pack.parts.map(field.value).filter { !$0.isEmpty }).sorted()
    }

    /// Query positions in the verified edition, never in an editor buffer.
    /// Test predicates on ONE segment before combining hits by printed word.
    /// This prevents borrowing a case from a suffix or an alternate reading.
    func search(_ query: Query, offset: Int = 0, limit: Int = 20) throws -> Page {
        try Task.checkCancellation()
        guard (0...77_797).contains(offset), (1...100).contains(limit) else { throw SearchError.page }
        guard query.word.utf16.prefix(129).count <= 128 else { throw SearchError.word }
        let term = query.word.trimmingCharacters(in: .whitespacesAndNewlines)
        let typed: ArabicWitness.Word?
        if term.isEmpty {
            typed = nil
        } else {
            let plain = String(term.unicodeScalars.filter { $0 != "ـ" })
            guard let word = ArabicWitness.Word.scan(plain).first, !word.key.isEmpty,
                  word.raw.utf8.elementsEqual(plain.utf8) else { throw SearchError.word }
            typed = word
        }
        for (field, value) in query.filters {
            guard !value.isEmpty, pack.parts.contains(where: { field.value(in: $0) == value })
            else { throw SearchError.filter }
        }
        // Classify each distinct bundle of labels once. The source is
        // immutable, and the only retained full records belong to this page.
        let parts = pack.parts.map { part in
            query.review.accepts(part) && query.filters.allSatisfy { $0.key.value(in: part) == $0.value }
        }
        let segments = pack.entries.map { entry in entry.indices.filter { parts[entry[$0]] } }
        let order: [(Int, Int, String)] = try pack.verses.keys.map { name in
            let fields = name.split(separator: ":")
            guard fields.count == 2, let chapter = Int(fields[0]), let verse = Int(fields[1]) else {
                throw SearchError.unavailable
            }
            return (chapter, verse, name)
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        var total = 0, count = 0, hits = [Match]()
        for (chapter, number, id) in order {
            try Task.checkCancellation()
            guard let verse = ArabicWitness.shared.verse(chapter: chapter, number: number), verse.id == id,
                  let row = pack.verses[id], row.count == 2 * verse.words.count else { throw SearchError.unavailable }
            for i in verse.words.indices {
                let source = row[2*i], entry = row[2*i+1]
                if source == 0 && entry == 0 { continue }
                guard source > 0, entry > 0, segments.indices.contains(entry) else { throw SearchError.unavailable }
                let matches = segments[entry]
                guard !matches.isEmpty else { continue }
                if let typed {
                    let word = verse.words[i]
                    guard typed.key == word.key else { continue }
                    // A bare search tolerates spelling variants. Supplied marks
                    // demand an exact base and compatible marks on each letter.
                    if typed.raw != typed.bare && typed.completing(from: word, strict: true) == nil { continue }
                }
                if total >= offset && hits.count < limit {
                    let record = Word(verseID: id, position: i, sourceID: source,
                                      parts: pack.entries[entry].map { pack.parts[$0] })
                    hits.append(Match(passage: verse, entry: record, segments: matches))
                }
                total += 1
                count += matches.count
            }
        }
        try Task.checkCancellation()
        return Page(total: total, segmentCount: count, rows: hits)
    }
}
