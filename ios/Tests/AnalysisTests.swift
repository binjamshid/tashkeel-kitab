import Foundation
import XCTest

final class AnalysisTests: XCTestCase {
    private func engine() throws -> TashkeelEngine {
        try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
    }

    func testComponentLocksAndCarrier() throws {
        let cases = try XCTUnwrap(ArabicMarks.merge("كتابه", "كِتَابَهُ", carrier: 3))
        XCTAssertEqual(cases.endings, "كتابَه")
        XCTAssertEqual(cases.internalOnly, "كِتَابهُ")
        let shadda = try XCTUnwrap(ArabicMarks.merge("علّم", "عَلَّمَ", carrier: 2))
        XCTAssertTrue(shadda.full.utf8.elementsEqual("عَلَّمَ".utf8))
        XCTAssertNil(ArabicMarks.merge("كُتِبَ", "كَتَبَ", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("أحمد", "احمد", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("قلم", "قَلَمُُ", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("لمْ", "لَمّ", carrier: nil))
    }

    func testRepeatedSpellingIsNotAnIdentity() throws {
        let engine = try engine()
        let text = "📖  جاء الطالب ثم رأيت الطالب"
        let first = try XCTUnwrap(engine.analyze(text))
        let matches = first.words.filter { $0.source == "الطالب" }
        XCTAssertEqual(matches.count, 2)
        guard matches.count == 2 else { return }
        XCTAssertNotEqual(matches[0].id, matches[1].id)
        XCTAssertTrue(matches[0].full.hasSuffix("بُ"))
        XCTAssertTrue(matches[1].full.hasSuffix("بَ"))
        let second = try XCTUnwrap(engine.analyze(text, choices: [matches[1].id: "الطالب"]))
        XCTAssertEqual(second.words.first(where: { $0.id == matches[0].id })?.full, matches[0].full)
        XCTAssertTrue(second.forms.full.hasSuffix("الطالب"))
        XCTAssertEqual(second.forms.raw, text)
    }

    func testMixedInputAndWindowEdges() throws {
        let engine = try engine()
        for n in [4095, 4096, 4097, 9123] {
            let text = String(repeating: "سلم ", count: n / 4) + String(repeating: " ", count: n % 4)
            let analysis = try XCTUnwrap(engine.analyze(text))
            XCTAssertEqual(analysis.words.count, n / 4)
            XCTAssertEqual(Set(analysis.words.map(\.id)).count, n / 4)
            XCTAssertTrue(analysis.partial)
            for mode in VowelMode.allCases {
                let clean = analysis.forms.text(for: mode).unicodeScalars.filter { !EngineGlyph.isMark($0) }
                XCTAssertTrue(clean.elementsEqual(text.unicodeScalars))
            }
        }
        let mixed = "a\u{301}،\t\u{2067}👨‍👩‍👧  كُتِبَ الدرس\u{2069}\r\n123"
        let result = try XCTUnwrap(engine.analyze(mixed))
        XCTAssertTrue(result.forms.full.utf8.starts(with: "a\u{301}،\t\u{2067}👨‍👩‍👧  كُتِبَ ".utf8))
        XCTAssertTrue(result.forms.full.hasSuffix("\u{2069}\r\n123"))
        XCTAssertTrue(result.words.last?.full.hasSuffix("سُ") == true)
        XCTAssertTrue(result.forms.full.utf8.elementsEqual(try XCTUnwrap(engine.analyze(result.forms.full)).forms.full.utf8))
    }

    func testPendingConstructPreservesBothOptions() throws {
        let engine = try engine()
        let pending = try XCTUnwrap(engine.keyboardForms(for: "في كتاب"))
        XCTAssertTrue(pending.full.hasSuffix("بِ"))
        XCTAssertTrue(pending.alternatives.contains(where: { $0.hasSuffix("بٍ") }))
        let next = try XCTUnwrap(engine.keyboardForms(for: pending.full + " الطالب"))
        XCTAssertTrue(next.full.hasSuffix("بِ"))
        let typed = try XCTUnwrap(engine.keyboardForms(for: "في كتابٍ"))
        XCTAssertTrue(typed.full.hasSuffix("بٍ"))
    }

    func testInternalModeOnIsolatedAndIndeclinableWords() throws {
        let engine = try engine()
        let word = try XCTUnwrap(engine.keyboardForms(for: "كتب"))
        XCTAssertEqual(word.full, "كَتَبَ")
        XCTAssertEqual(word.internalOnly, "كَتَب")
        XCTAssertEqual(word.endings, "كتبَ")
        XCTAssertEqual(try XCTUnwrap(engine.keyboardForms(for: "كتبُ")).internalOnly.last, "بُ")
        XCTAssertTrue(try XCTUnwrap(engine.analyze("كَتَبَ الطالب")).forms.internalOnly.hasPrefix("كَتَبَ "))
        XCTAssertEqual(try XCTUnwrap(engine.keyboardForms(for: "في كتابه")).internalOnly, "فِي كِتَابهِ")
    }

    func testOccurrenceRangesSurviveCliticsAndEmoji() throws {
        let source = "🌙  وَبِكِتابه ثم كتابه"
        let result = try XCTUnwrap(try engine().analyze(source))
        let first = try XCTUnwrap(result.words.first)
        XCTAssertEqual(first.range.location, 4)
        XCTAssertTrue((source as NSString).substring(with: first.range).utf8.elementsEqual(first.source.utf8))
        XCTAssertEqual(first.decision.cuts, [1, 2, 6])
        XCTAssertTrue(first.parts.joined().utf8.elementsEqual(first.full.utf8))
        let last = try XCTUnwrap(result.words.last)
        XCTAssertEqual(last.decision.cuts, [4])
        XCTAssertNotEqual(first.id, last.id)
    }

    func testOptionalEditorFaceUsesItsOwnPin() throws {
        XCTAssertNil(TashkeelEngine.contextual(url: EngineTests.fontURL))
        let url = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf")
        if let url {
            let candidate = try XCTUnwrap(TashkeelEngine.contextual(url: url))
            XCTAssertNil(TashkeelEngine(fontURL: url))
            let forms = try XCTUnwrap(candidate.forms(for: "جاء الطالب"))
            XCTAssertTrue(forms.full.hasSuffix("بُ"))
            XCTAssertTrue(try XCTUnwrap(candidate.forms(for: "قرأت كتابه")).full.hasSuffix("بَهُ"))
        } else {
            XCTAssertNotNil(try engine().forms(for: "جاء الطالب"))
        }
    }

    func testBadChoicesCannotChangeSource() throws {
        let engine = try engine()
        for wrong in ["بديل", "كتاب  ", "كتاب\u{200f}", "كِتَابُُ"] {
            let output = try XCTUnwrap(engine.analyze("كتاب", choices: [0: wrong]))
            XCTAssertEqual(output.forms.full, "كتاب")
            XCTAssertTrue(output.words.first?.conflict == true)
        }
    }
}
