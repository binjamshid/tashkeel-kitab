import CryptoKit
import Foundation
import XCTest

final class SentenceTests: XCTestCase {
    private func withFixture(_ body: (URL, String) throws -> Void) throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var data = Data("TKBIDI01".utf8)
        data.append(Data(count: ArabicSentence.byteCount - data.count))
        // Final layer bias for fatḥa. 0x4000 is 2 in binary16.
        data[data.count - 30 + 4*2 + 1] = 0x40
        try data.write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        try body(file, SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
    }

    func testImmutableWeightsAndTypedEvidence() throws {
        try withFixture { file, digest in
            let model = try XCTUnwrap(ArabicSentence(url: file, expectedDigest: digest))
            let words = ["ب", "كُتب", "عَلِّمَ", "رَحْمَٰن", "قَُ", "🖋️", "شَدّ"]
            let predicted = try XCTUnwrap(model.predict(words))
            XCTAssertEqual(predicted.count, words.count)
            XCTAssertEqual(predicted[0]?.full, "بَ")
            XCTAssertEqual(predicted[1]?.full, "كُتَبَ")
            XCTAssertTrue(try XCTUnwrap(predicted[2]).full.utf8.elementsEqual(words[2].utf8))
            XCTAssertEqual(predicted[3]?.full, "رَحْمَٰنَ")
            XCTAssertNil(predicted[4])
            XCTAssertNil(predicted[5])
            XCTAssertTrue(try XCTUnwrap(predicted[6]).full.hasPrefix("شَدّ"))
            XCTAssertNil(ArabicSentence(url: file, expectedDigest: String(repeating: "0", count: 64)))
        }
    }

    func testWindowsAndBarriers() throws {
        try withFixture { file, digest in
            let model = try XCTUnwrap(ArabicSentence(url: file, expectedDigest: digest))
            let words = (1...65).map { String(repeating: "س", count: $0 % 33 + 1) }
            let output = try XCTUnwrap(model.predict(words))
            XCTAssertEqual(output.count, words.count)
            for (word, result) in zip(words, output) {
                if word.count > 32 { XCTAssertNil(result) }
                else { XCTAssertEqual(result?.full, String(repeating: "سَ", count: word.count)) }
            }
        }
    }

    func testRejectWrongMagicAndNonfiniteValues() throws {
        try withFixture { file, _ in
            let correct = try Data(contentsOf: file)
            for (index, byte) in [(0, UInt8(0)), (9, UInt8(0x7c))] {
                var data = correct
                data[index] = byte
                try data.write(to: file)
                let pin = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                XCTAssertNil(ArabicSentence(url: file, expectedDigest: pin))
            }
            try correct.dropLast().write(to: file)
            XCTAssertNil(ArabicSentence(url: file, expectedDigest: ""))
        }
    }

    func testKeyboardSeesOnlyThePendingCompositionAndTwoLeftWords() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var data = Data("TKKEYS01".utf8)
        data.append(Data(count: ArabicSentence.keyboardBytes - data.count))
        data[data.count - 21] = 0x40
        try data.write(to: file)
        let pin = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertNil(ArabicSentence(url: file, expectedDigest: pin))
        let model = try XCTUnwrap(ArabicSentence(url: file, expectedDigest: pin, keyboard: true))
        let output = try XCTUnwrap(model.predict(["كُتِبَ", "هذا", "على", "عِلْم"]))
        XCTAssertTrue(output.dropLast().allSatisfy { $0 == nil })
        XCTAssertEqual(try XCTUnwrap(output.last!).full, "عِلْمَ")
        XCTAssertTrue(try XCTUnwrap(model.predict(["أمر", "نص", "🛑"])).allSatisfy { $0 == nil })
        if let real = ArabicProviders.keyboard() {
            let a = try XCTUnwrap(real.predict(["قال", "كنت", "في", "البيت"]))
            let b = try XCTUnwrap(real.predict(["سمعت", "كنت", "في", "البيت"]))
            XCTAssertEqual(try XCTUnwrap(a.last!).full, try XCTUnwrap(b.last!).full)
        } else {
            XCTAssertNil(ArabicProviders.keyboardPin)
        }
    }

    func testWidePrefixHasIndependentLayoutAndIdenticalVisibility() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var data = Data("TKKEYS02".utf8) + Data(count: 1_671_198)
        data[data.count - 21] = 0x40
        func open(_ raw: Data, keyboard: Bool = true) throws -> ArabicSentence? {
            try raw.write(to: file)
            let pin = SHA256.hash(data: raw).map { String(format: "%02x", $0) }.joined()
            return ArabicSentence(url: file, expectedDigest: pin, keyboard: keyboard)
        }
        XCTAssertNil(try open(data, keyboard: false))
        let model = try XCTUnwrap(open(data))
        let before = "غَيَّرَ"
        let result = try XCTUnwrap(model.predict([before, "كُتُب", "في", "عِلْم"]))
        XCTAssertEqual(result.count, 4)
        XCTAssertTrue(result.dropLast().allSatisfy { $0 == nil })
        XCTAssertEqual(result.last??.full, "عِلْمَ")
        XCTAssertNil(try open(Data("TKKEYS01".utf8) + data.dropFirst(8)))
        XCTAssertNil(try open(data.dropLast(2)))
        data[9] = 0x7c
        XCTAssertNil(try open(data))
    }

    func testIncompleteLongClauseRechecksSoftGenitivesAndHostVowels() throws {
        let noun = try XCTUnwrap(ArabicGrammar.analyze(["في", "المعلم"], baseline: []).last)
        XCTAssertEqual(noun.role, "اسم مجرور")
        let alternative = ArabicSentence.Reading(full: "الْمُعَلِّمُ", probabilities: Array(repeating: 0.98, count: 6), next: nil)
        let genitive = "الْمُعَلِّمِ"
        XCTAssertEqual(alternative.select(local: genitive, decision: noun, words: 12, allLabeled: false),
                       alternative.full)
        XCTAssertEqual(alternative.select(local: genitive, decision: noun, words: 12, allLabeled: false,
                                          fixedContext: true), genitive)
        XCTAssertEqual(alternative.select(local: genitive, decision: noun, words: 12, allLabeled: true), genitive)
        XCTAssertEqual(alternative.select(local: genitive, decision: noun, words: 3, allLabeled: false), genitive)
        XCTAssertEqual(alternative.select(local: genitive, decision: noun, words: 3, allLabeled: true, pending: true), genitive)
        var locked = noun
        locked.linkedReading = true
        XCTAssertEqual(alternative.select(local: genitive, decision: locked, words: 12, allLabeled: false), genitive)
        let weak = ArabicSentence.Reading(full: alternative.full, probabilities: Array(repeating: 0.15, count: 6), next: nil)
        XCTAssertEqual(weak.select(local: genitive, decision: noun, words: 12, allLabeled: false), genitive)
        let withSuffix = try XCTUnwrap(ArabicGrammar.analyze(["في", "كتابه"], baseline: []).last)
        let lexical = ArabicSentence.Reading(full: "كِتَابِهِ", probabilities: Array(repeating: 0.97, count: 5), next: nil)
        let local = "كُتَّابِهِ"
        XCTAssertEqual(lexical.select(local: local, decision: withSuffix, words: 10, allLabeled: false), lexical.full)
    }

    func testPrefixChoiceComparesOnlyExistingCompatibleReadings() throws {
        let actor = try XCTUnwrap(ArabicGrammar.analyze(["جاء","الباحث"], baseline: []).last)
        let noun = ArabicSentence.Reading(full: "الْبَاحِثُ", probabilities: Array(repeating: 0.97, count: 6), next: nil)
        XCTAssertEqual(noun.select(local: "الْبَاحَثُ", decision: actor, words: 2, allLabeled: true, pending: true),
                       noun.full)
        let weak = ArabicSentence.Reading(full: "عِلْمِ", probabilities: [0.99,0.99,0.53], next: "عِلْمٌ")
        let isolated = try XCTUnwrap(ArabicGrammar.analyze(["علم"], baseline: []).first)
        XCTAssertEqual(weak.select(local: weak.full, decision: isolated, words: 1, allLabeled: false, pending: true),
                       "عِلْمٌ")
        let genitive = try XCTUnwrap(ArabicGrammar.analyze(["في","علم"], baseline: []).last)
        XCTAssertEqual(weak.select(local: weak.full, decision: genitive, words: 2, allLabeled: true, pending: true),
                       weak.full)
        let otherStem = ArabicSentence.Reading(full: weak.full, probabilities: weak.probabilities, next: "عَلَمٌ")
        XCTAssertEqual(otherStem.select(local: weak.full, decision: isolated, words: 1, allLabeled: false, pending: true),
                       weak.full)
        let speaker = try XCTUnwrap(ArabicGrammar.analyze(["قرأت"], baseline: []).first)
        let feminine = ArabicSentence.Reading(full: "قَرَأَتْ", probabilities: [1,1,1,1], next: nil)
        XCTAssertEqual(feminine.select(local: "قَرَأْتُ", decision: speaker, words: 1, allLabeled: true, pending: true),
                       "قَرَأْتُ")
    }

    func testEqualSizeEditorAndKeyboardReadersRequireDistinctHeadersAndPins() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        var raw = Data("TKKEYS03".utf8) + Data(count: ArabicSentence.byteCount - 8)
        raw[raw.count - 21] = 0x40
        func digest(_ data: Data) -> String {
            SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        let keyboardPin = digest(raw)
        try raw.write(to: file)
        let model = try XCTUnwrap(ArabicSentence(url: file, expectedDigest: keyboardPin, keyboard: true))
        XCTAssertTrue(model.keyboardOnly)
        XCTAssertNil(ArabicSentence(url: file, expectedDigest: keyboardPin))
        let left = ["قَرَأَ", "من", "قبل", "عِلْم"]
        let result = try XCTUnwrap(model.predict(left))
        XCTAssertEqual(result.count, left.count)
        XCTAssertTrue(result.dropLast().allSatisfy { $0 == nil })
        XCTAssertEqual(result.last??.full, "عِلْمَ")
        let other = try XCTUnwrap(model.predict(["كَلِمَة", "من", "قبل", "عِلْم"]))
        XCTAssertEqual(result.last??.full, other.last??.full)
        let editor = Data("TKBIDI01".utf8) + raw.dropFirst(8)
        try editor.write(to: file)
        XCTAssertNotNil(ArabicSentence(url: file, expectedDigest: digest(editor)))
        XCTAssertNil(ArabicSentence(url: file, expectedDigest: keyboardPin, keyboard: true))
        XCTAssertNil(ArabicSentence(url: file, expectedDigest: digest(editor), keyboard: true))
        raw[9] = 0x7c
        try raw.write(to: file)
        XCTAssertNil(ArabicSentence(url: file, expectedDigest: digest(raw), keyboard: true))
    }

}
