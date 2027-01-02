import Foundation
import XCTest

final class ProsodyTests: XCTestCase {
    func testAudibleUnitsAndFinalLengthening() {
        for (phrase, expected) in [
            ("سَلَامٌ", "11010"), ("عَلَيْكُمْ", "11010"),
            ("الْكِتَابُ", "1011010"), ("الشَّمْسُ", "101010"),
            ("فِي الْبَيْتِ", "101010"), ("قَلَمًا", "1110"),
            ("شَدَّ", "1010"), ("آدَمُ", "10110"), ("غَادَرُوا", "10110"),
            ("يَا صَدِيقِي", "1011010"), ("هَٰذَا", "1010")
        ] {
            XCTAssertEqual(ArabicProsody.sound(phrase), expected, phrase)
        }
        for unsupported in ["", "الشمس", "كُتِبَ X", "دَّْرْسٌ", "رَأَيْتُ 3", "بَِابٌ", "ْنُورٌ"] {
            XCTAssertNil(ArabicProsody.sound(unsupported), unsupported)
        }
    }

    func testPatternsMatchWholeHemistichsAndRetainTies() {
        let patterns = [
            ("الطويل", "11010 1101010 11010 110110"),
            ("المديد", "1011010 10110 1011010"),
            ("البسيط", "1010110 10110 1010110 1110"),
            ("الوافر", "1101110 1101110 11010"),
            ("الكامل", "1110110 1110110 1110110"),
            ("الهزج", "1101010 1101010"),
            ("الرجز", "1010110 1010110 1010110"),
            ("الرمل", "1011010 1011010 10110"),
            ("السريع", "1010110 1010110 10110"),
            ("المنسرح", "1010110 1010101 101110"),
            ("الخفيف", "1011010 1010110 1011010"),
            ("المضارع", "110101 1011010"),
            ("المقتضب", "101101 101110"),
            ("المجتث", "1010110 1011010"),
            ("المتقارب", "11010 11010 11010 11010"),
            ("المتدارك", "10110 10110 10110 10110")
        ]
        for (name, spelling) in patterns {
            let trace = spelling.replacingOccurrences(of: " ", with: "")
            let matched = ArabicProsody.matches(trace)
            XCTAssertTrue(matched.contains { $0.ar == name }, name)
            XCTAssertFalse(matched.contains { $0.en.isEmpty || $0.feet.isEmpty })
            for match in matched {
                XCTAssertEqual(match.feet.map(\.rhythm).joined(), trace)
                XCTAssertTrue(match.feet.allSatisfy { !$0.name.isEmpty && !$0.rhythm.isEmpty })
            }
            XCTAssertFalse(ArabicProsody.matches("0" + trace).contains { $0.ar == name }, name)
        }
        let overlap = ArabicProsody.matches(String(repeating: "1010110", count: 3)).map(\.ar)
        XCTAssertTrue(overlap.contains("الرجز") && overlap.contains("الكامل"))
        XCTAssertTrue(ArabicProsody.matches("11x11").isEmpty)
        XCTAssertTrue(ArabicProsody.matches("").isEmpty)
    }

    func testPairedLinesKeepRhymeAndTextIndependent() throws {
        let half = "سَلَامٌ عَلَيْكُمْ سَلَامٌ عَلَيْكُمْ"
        let source = half + " // " + half + "\n" + half + " // " + half
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let analysis = try XCTUnwrap(engine.analyze(source))
        let result = try XCTUnwrap(ArabicProsody.study(analysis, accepted: [:]))
        XCTAssertEqual(result.lines.count, 4)
        XCTAssertTrue(result.lines.allSatisfy { $0.matches.contains { $0.ar == "المتقارب" } })
        XCTAssertTrue(result.common.contains { $0.ar == "المتقارب" })
        XCTAssertEqual(result.repeatedEnding, "م")
        XCTAssertTrue(result.suggestions.isEmpty)
        XCTAssertTrue(analysis.forms.raw.utf8.elementsEqual(source.utf8))
        let mismatch = try XCTUnwrap(engine.analyze(half + "\nلَنَا دَارٌ لَنَا بَيْتٌ"))
        XCTAssertTrue(try XCTUnwrap(ArabicProsody.study(mismatch, accepted: [:])).common.isEmpty)
    }

    func testNoScansionOfProtectedTextForeignTokensOrUnboundedInput() throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let verse = try XCTUnwrap(ArabicWitness.shared.verse(chapter: 35, number: 28))
        for text in [verse.text, "كل نفس ذائقة الموت", "وَجَدْتُ test سَلَامًا", "الْبَيْتُ 123", "",
                     String(repeating: "سَلَامٌ ", count: 35)] {
            let r = try XCTUnwrap(engine.analyze(text))
            XCTAssertNil(ArabicProsody.study(r, accepted: [:]))
        }
    }

    func testMeterCanRankAnExistingChoiceButNeverChangeIt() throws {
        let half = "سَلَامٌ عَلَيْكُمْ سَلَامٌ عَلَيْكُمْ"
        let source = "سلام عَلَيْكُمْ سَلَامٌ عَلَيْكُمْ\n" + half
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let r = try XCTUnwrap(engine.analyze(source))
        var words = r.words
        let w = try XCTUnwrap(words.first)
        words[0] = ArabicAnalysis.Word(id: w.id, source: w.source, full: "سُلَّامٌ", decision: w.decision,
            governor: nil, alternatives: ["سَلَامٌ", "دَرْسٌ"], protected: false, conflict: false, limitedContext: false)
        let fixture = ArabicAnalysis(forms: r.forms, words: words, completion: r.completion,
            modelAvailable: r.modelAvailable, referenceAvailable: r.referenceAvailable, partial: false)
        let study = try XCTUnwrap(ArabicProsody.study(fixture, accepted: [:]))
        XCTAssertEqual(study.suggestions.map(\.reading), ["سَلَامٌ"])
        XCTAssertEqual(study.suggestions.first?.id, w.id)
        XCTAssertEqual(study.suggestions.first?.preview, half)
        XCTAssertEqual(fixture.words[0].full, "سُلَّامٌ")
        XCTAssertTrue(try XCTUnwrap(ArabicProsody.study(fixture, accepted: [w.id: "سُلَّامٌ"])).suggestions.isEmpty)
    }
}
