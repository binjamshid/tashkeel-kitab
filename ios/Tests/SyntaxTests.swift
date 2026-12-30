import CryptoKit
import Foundation
import XCTest

final class SyntaxTests: XCTestCase {
    private func predicted(_ part: ArabicSyntax.Part, _ state: ArabicSyntax.State,
                           link: ArabicSyntax.Link = .other, head: Int? = nil,
                           score: Float = 0.95) -> ArabicSyntax.Hint {
        .init(part: part, link: link, state: state, head: head,
              partScore: score, linkScore: score, stateScore: score, headScore: score)
    }

    func testEvidenceCannotInventAnAttachmentOrOverrideAnIncompatibleEnding() throws {
        let words = ["شهد", "المعرض", "تطورا"]
        var unknown = try XCTUnwrap(ArabicGrammar.analyze(["لوزم"], baseline: ["لوزم"]).first)
        unknown.uncertain = true
        unknown.role = "غير محسوم"
        unknown.carrier = nil
        unknown.reading = "تَطَوُّرًا"
        let hint = predicted(.noun, .accusative, link: .object, head: 0)
        let hints = [predicted(.perfect, .other), predicted(.noun, .nominative), hint]
        let d = ArabicSyntax.refine(unknown, reading: unknown.reading, index: 2, words: words, hints: hints)
        XCTAssertEqual(d.role, "مفعول به")
        XCTAssertEqual(d.governor, 0)
        XCTAssertEqual(d.carrier, 3)
        XCTAssertTrue(d.uncertain)
        let weak = ArabicSyntax.refine(unknown, reading: unknown.reading, index: 2, words: words,
                                       hints: [nil, nil, hint])
        XCTAssertNil(weak.governor)
        XCTAssertEqual(weak.role, "غير محسوم")
        XCTAssertEqual(weak.state, "منصوب")
        for vote in [predicted(.imperfect, .jussive), predicted(.noun, .genitive),
                     predicted(.noun, .accusative, score: 0.30)] {
            let result = ArabicSyntax.refine(unknown, reading: unknown.reading, index: 2,
                                              words: words, hints: [nil, nil, vote])
            XCTAssertEqual(result.reading, unknown.reading)
            XCTAssertEqual(result.reason, unknown.reason)
        }
    }

    func testModelPairingAndTreeBounds() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func tree(_ nodes: [[Int]], provider: String = "test") throws -> ArabicSelection? {
            let data = try JSONSerialization.data(withJSONObject: ["version":1, "provider":"test", "nodes":nodes])
            try data.write(to: file)
            let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return ArabicSelection(url: file, digest: sha, provider: provider)
        }
        let root = [[4, 700, 1, 2], [0], [1]]
        let valid = try XCTUnwrap(tree(root))
        var features = [Int](repeating: 0, count: ArabicSelection.featureCount)
        XCTAssertFalse(valid.useSentence(features))
        features[4] = 701
        XCTAssertTrue(valid.useSentence(features))
        XCTAssertNil(try tree(root, provider: "different"))
        XCTAssertNil(try tree([[4, 700, 1, 0], [0]]))
        XCTAssertNil(try tree([[4, 700, 1, 2], [0]]))
        XCTAssertNil(try tree([[99, 700, 1, 2], [0], [1]]))
    }

    func testApplicationResourceContract() throws {
        let providers = try XCTUnwrap(ArabicProviders())
        XCTAssertEqual(providers.sentence != nil, ArabicProviders.sentencePin != nil)
        XCTAssertEqual(providers.syntax != nil, ArabicProviders.syntaxPin != nil)
        XCTAssertEqual(providers.selection != nil, ArabicProviders.selectionPin != nil)
        if let syntax = providers.syntax {
            let words = Array(repeating: ["كُتِبَ", "الكتاب", "في", "غرفة"], count: 12).flatMap { $0 }
            let result = try XCTUnwrap(syntax.predict(words))
            XCTAssertEqual(result.count, words.count)
            for (i, item) in result.enumerated() {
                let h = try XCTUnwrap(item)
                XCTAssertTrue((0...1).contains(h.stateScore))
                if let head = h.head { XCTAssertTrue(words.indices.contains(head) && head != i) }
            }
        }
        if let provider = providers.sentence {
            let controls = ["غرفة", "مُسْتَعَارَة", "الذَّهب", "ليْلٌ"]
            let prediction = try XCTUnwrap(provider.predict(controls))
            for (raw, result) in zip(controls, prediction) {
                let value = try XCTUnwrap(result)
                XCTAssertTrue(try XCTUnwrap(ArabicMarks.merge(raw, value.full, carrier: nil)).full.utf8.elementsEqual(value.full.utf8))
            }
        }
    }
}
