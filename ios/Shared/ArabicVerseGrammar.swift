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
        var needsReview: Bool {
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
