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

    func testAnAttachedRoleNeedsTheLocalConstructionAndVoice() throws {
        let unknown = try XCTUnwrap(ArabicGrammar.analyze(["لوزم"], baseline: []).first)
        func resolve(_ words: [String], _ reading: String, _ hints: [ArabicSyntax.Hint?]) -> ArabicGrammar.Decision {
            ArabicSyntax.refine(unknown, reading: reading, index: words.count - 1, words: words, hints: hints)
        }
        let perfect = predicted(.perfect, .other)
        let patient = predicted(.noun, .nominative, link: .deputy, head: 0)
        let decided = resolve(["أُعْلِنَ", "القرار"], "الْقَرَارُ", [perfect, patient])
        XCTAssertEqual(decided.role, "نائب فاعل")
        XCTAssertEqual(decided.governor, 0)
        XCTAssertTrue(decided.uncertain)
        let agent = predicted(.noun, .nominative, link: .subject, head: 0)
        let blocked = resolve(["أُعْلِنَ", "القرار"], "الْقَرَارُ", [perfect, agent])
        XCTAssertNotEqual(blocked.role, "فاعل")
        XCTAssertNil(blocked.governor)
        let inverse = resolve(["أَعْلَنَ", "الرئيس"], "الرَّئِيسُ", [perfect, patient])
        XCTAssertNotEqual(inverse.role, "نائب فاعل")
        let coordinate = predicted(.noun, .nominative, link: .coordinated, head: 0)
        let grouped = resolve(["الرئيس", "ثم", "المدير"], "الْمُدِيرُ",
                              [agent, predicted(.coordinating, .other), coordinate])
        XCTAssertEqual(grouped.role, "معطوف")
        XCTAssertEqual(grouped.governor, 0)
        let plain = resolve(["الرئيس", "مع", "المدير"], "الْمُدِيرُ",
                            [agent, predicted(.adposition, .other), coordinate])
        XCTAssertNotEqual(plain.role, "معطوف")
        let adp = predicted(.adposition, .other)
        let dependent = predicted(.noun, .genitive)
        let literal = resolve(["في", "الصين"], "الصِّينِ", [adp, dependent])
        XCTAssertEqual(literal.role, "اسم مجرور")
        XCTAssertEqual(literal.sign, "الكسرة الظاهرة")
        XCTAssertEqual(literal.carrier, 4)
        let who = resolve(["مَن", "المسافر"], "الْمُسَافِرِ", [adp, dependent])
        XCTAssertNotEqual(who.role, "اسم مجرور")
        let dual = resolve(["في", "الصفين"], "الصَّفَّيْنِ", [adp, dependent])
        XCTAssertNotEqual(dual.sign, "الكسرة الظاهرة")
        let suffix = resolve(["من", "صفه"], "صَفِّهِ", [adp, dependent])
        XCTAssertNotEqual(suffix.carrier, 2)
    }

    func testAdjectiveAndConstructAreNotInterchangeable() throws {
        let unknown = try XCTUnwrap(ArabicGrammar.analyze(["لوزم"], baseline: []).first)
        let noun = predicted(.noun, .genitive)
        let adjective = predicted(.adjective, .genitive, link: .adjective, head: 1)
        let words = ["في", "المنطقة", "الصناعية"]
        let phrase = ArabicSyntax.refine(unknown, reading: "الصِّنَاعِيَّةِ", index: 2,
            words: words, hints: [predicted(.adposition, .other), noun, adjective])
        XCTAssertEqual(phrase.role, "نعت")
        XCTAssertEqual(phrase.governor, 1)
        let wrong = ArabicSyntax.refine(unknown, reading: "الصِّنَاعِيَّةِ", index: 2, words: words,
            hints: [predicted(.adposition, .other), noun, predicted(.noun, .genitive, link: .dependent, head: 1)])
        XCTAssertNotEqual(wrong.role, "مضاف إليه")
        let nunation = ArabicSyntax.refine(unknown, reading: "الْمَدِينَةِ", index: 1, words: ["بَابٌ", "المدينة"],
            hints: [predicted(.noun, .nominative), predicted(.noun, .genitive, link: .dependent, head: 0)])
        XCTAssertNotEqual(nunation.role, "مضاف إليه")
        let misdirected = ArabicSyntax.refine(unknown, reading: "الْمَدِينَةِ", index: 1,
            words: ["باب", "المدينةِ"], hints: [noun, predicted(.noun, .genitive, link: .dependent, head: 2)])
        XCTAssertNil(misdirected.governor)
    }

    func testVoiceIsResolvedFromTheDisplayedPredicateNotWordOrder() throws {
        let unknown = try XCTUnwrap(ArabicGrammar.analyze(["لوزم"], baseline: []).first)
        let child = predicted(.noun, .nominative, link: .subject, head: 0)
        for (verb, voiced, tense, passive) in [
            ("أعلن", "أُعْلِنَ", ArabicSyntax.Part.perfect, true),
            ("أعلن", "أَعْلَنَ", .perfect, false),
            ("يعلن", "يُعْلَنُ", .imperfect, true),
            ("يعلن", "يُعْلِنُ", .imperfect, false),
            ("ونشر", "وَنُشِرَ", .perfect, true),
            ("نشرت", "نُشِرَتِ", .perfect, true)
        ] {
            let hint = predicted(tense, .other)
            let shown = ArabicAnalysis.Word(id: 0, source: verb, full: voiced, decision: unknown, governor: nil,
                                             alternatives: [], protected: false, conflict: false, limitedContext: false)
            let d = ArabicSyntax.refine(unknown, reading: "الْخَبَرُ", index: 1, words: [verb,"الخبر"],
                                        hints: [hint,child], preceding: [shown])
            XCTAssertEqual(d.role, passive ? "نائب فاعل" : "فاعل", voiced)
            XCTAssertEqual(d.governor, 0)
            XCTAssertTrue(d.uncertain)
            let blocked = ArabicSyntax.refine(unknown, reading: "الْخَبَرُ", index: 1,
                    words: [verb,"الخبر"], hints: [nil,child], preceding: [shown])
            XCTAssertNil(blocked.governor)
        }
    }

    func testPrepositionAndClausalBoundariesInRoleHints() throws {
        let old = try XCTUnwrap(ArabicGrammar.analyze(["لوزم"], baseline: []).first)
        let adp = predicted(.adposition, .other)
        let dependent = predicted(.noun, .genitive)
        let attached = ArabicSyntax.refine(old, reading: "الْمَدِينَةِ", index: 1, words: ["وفي","المدينة"],
                                            hints: [adp,dependent])
        XCTAssertEqual(attached.role, "اسم مجرور")
        XCTAssertEqual(attached.governor, 0)
        let homograph = ArabicSyntax.refine(old, reading: "الْمَدِينَةِ", index: 1, words: ["وَمَنْ","المدينة"],
                                             hints: [adp,dependent])
        XCTAssertNil(homograph.governor)
        let verbal = predicted(.imperfect, .indicative)
        let relative = ArabicSyntax.refine(old, reading: "يَعْمَلُ", index: 1, words: ["ومن", "يعمل"],
                                           hints: [nil, verbal])
        XCTAssertEqual(relative.state, "مرفوع")
        let subordinated = ArabicSyntax.refine(old, reading: "يَرْجِعَ", index: 1, words: ["حتى", "يرجع"],
                                               hints: [nil, predicted(.imperfect, .subjunctive)])
        XCTAssertEqual(subordinated.state, "منصوب")
        XCTAssertEqual(subordinated.governor, 0)
        XCTAssertNotEqual(ArabicSyntax.refine(old, reading: "يَعْمَلُ", index: 1, words: ["مِنْ", "يعمل"],
                                              hints: [adp, verbal]).pos, "فعل مضارع")
        let noun = predicted(.noun, .genitive)
        let adj = predicted(.adjective, .genitive, link: .adjective, head: 0)
        let r = ArabicSyntax.refine(old, reading: "الْكَبِيرَةِ", index: 1, words: ["بالمدينة", "الكبيرة"],
                                      hints: [noun, adj])
        XCTAssertEqual(r.role, "نعت")
        XCTAssertEqual(r.governor, 0)
    }
}
