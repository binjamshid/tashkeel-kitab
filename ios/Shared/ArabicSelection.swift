import Foundation
import CryptoKit

/// A frozen validation-time comparison between whole readings. Nodes can
/// only point forward. The model is bound to its exact sentence provider.
struct ArabicSelection: Sendable {
    struct Evidence: Sendable, Encodable {
        let offset: Int
        let features: [Int]
        let choices: [[Int]]
    }

    private struct Tree: Decodable, Sendable {
        let version: Int
        let provider: String
        let nodes: [[Int]]
    }
    private let nodes: [[Int]]
    static let featureCount = 33

    init?(url: URL, digest: String, provider: String) {
        guard url.isFileURL, (url.host ?? "").isEmpty,
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, (1...128_000).contains(size),
              let data = try? Data(contentsOf: url), data.count == size,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest,
              let payload = try? JSONDecoder().decode(Tree.self, from: data),
              payload.version == 1, payload.provider == provider, (1...2047).contains(payload.nodes.count)
        else { return nil }
        for (index, entry) in payload.nodes.enumerated() {
            if entry.count == 1 {
                guard (0...1).contains(entry[0]) else { return nil }
            } else {
                guard entry.count == 4, (0..<Self.featureCount).contains(entry[0]),
                      (0...1000).contains(entry[1]),
                      entry[2] > index, entry[3] > index, entry[2] < payload.nodes.count, entry[3] < payload.nodes.count
                else { return nil }
            }
        }
        nodes = payload.nodes
    }

    func useSentence(_ features: [Int]) -> Bool {
        guard features.count == Self.featureCount else { return false }
        var index = 0
        while nodes[index].count == 4 {
            let node = nodes[index]
            index = features[node[0]] <= node[1] ? node[2] : node[3]
        }
        return nodes[index][0] == 1
    }

    static func labels(_ word: String) -> [Int] {
        let vowels = Array("ًٌٍَُِْ".unicodeScalars)
        return (ArabicMarks.units(word) ?? []).map { unit in
            let mark = unit.dropFirst().first(where: ArabicMarks.short)
            return (unit.contains("ّ") ? 8 : 0) + (mark.flatMap { vowels.firstIndex(of: $0) }.map { $0+1 } ?? 0)
        }
    }

    static func compare(offset: Int, raw: String, local: String, sentence: ArabicSentence.Reading,
                        font: String, scored: String, decision: ArabicGrammar.Decision,
                        index: Int, count: Int, allLabeled: Bool, mean: Int) -> Evidence? {
        let a = labels(local), b = labels(sentence.full)
        guard !a.isEmpty, a.count == b.count, a.count == sentence.probabilities.count else { return nil }
        let p = sentence.probabilities.map { min(1000, max(0, Int(($0 * 1000).rounded()))) }
        let diff = a.indices.filter { a[$0] != b[$0] }
        let positions = diff.map { p[$0] }
        let prior = labels(font), ranked = labels(scored), syntax = labels(decision.reading)
        let last = a.count-1
        func flag(_ value: Bool) -> Int { value ? 1 : 0 }
        let features: [Int] = [
            count, index, count-index-1, a.count, p[last], p.min() ?? 0, p.reduce(0, +)/p.count,
            diff.count, positions.min() ?? 0, positions.max() ?? 0,
            positions.reduce(0, +)/max(1, positions.count), mean, a[last], b[last],
            flag(a[last] == b[last]), flag(decision.uncertain), flag(decision.hasResolvedRole),
            flag(decision.governor != nil), flag(allLabeled), flag(decision.carrier == last),
            flag(decision.pos.hasPrefix("فعل")), flag(decision.pos.hasPrefix("اسم")),
            flag(a == prior), flag(a == ranked), flag(a == syntax), flag(b == prior),
            flag(b == ranked), flag(b == syntax), flag(prior.last == b.last),
            flag(ranked.last == b.last), flag(syntax.last == b.last),
            flag(raw.hasPrefix("ال")), flag(raw.unicodeScalars.contains(where: EngineGlyph.isMark))
        ]
        return Evidence(offset: offset, features: features, choices: [a, b])
    }
}
