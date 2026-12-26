import XCTest

final class EngineGlyphTests: XCTestCase {
    func testMergedLamLamHehUsesThePrecedingBaseForKasraPlacement() throws {
        let initial = try cluster("uni064406440647", "uni0651064E", "uni0670.lellah", "uni0650.lowered")
        assertMarks(EngineGlyph.resolve([initial, [], []], for: Array("لله".unicodeScalars)), [
            "", "\u{0651}\u{064E}\u{0670}", "\u{0650}"
        ])

        let waw = try cluster("uni0648", "uni064E")
        let medial = try cluster("uni064406440647.alt", "uni0650", "uni06510670", "uni064F.short")
        assertMarks(EngineGlyph.resolve([waw, medial, [], []], for: Array("ولله".unicodeScalars)), [
            "\u{064E}", "\u{0650}", "\u{0651}\u{0670}", "\u{064F}"
        ])

        let alef = try cluster("uni0627")
        let afterAlef = try cluster("uni064406440647", "uni0650", "uni06510670")
        assertMarks(EngineGlyph.resolve([alef, afterAlef, [], []], for: Array("الله".unicodeScalars)), [
            "", "", "\u{0651}\u{0670}", "\u{0650}"
        ])
    }

    func testFourBaseLigatureRequiresUnambiguousMarks() throws {
        let plain = Array("فلله".unicodeScalars)
        let ligature = try cluster("uni0641064406440647.alt")
        assertMarks(EngineGlyph.resolve([ligature, [], [], []], for: plain), ["", "", "", ""])
        let marks = try cluster("uni0641064406440647", "uni064E")
        XCTAssertNil(EngineGlyph.resolve([marks, [], [], []], for: plain))
    }

    func testLamAlefAndHamzaVariantsKeepDistinctBaseOffsets() throws {
        let lam = try cluster("uni0644.init.preAlef", "uni0652.downOpen")
        let alef = try cluster("uni0627.fina.postLamIni.small", "uni0654064F.filled")
        assertMarks(EngineGlyph.resolve([lam, alef], for: Array("لأ".unicodeScalars)), ["\u{0652}", "\u{064F}"])
        XCTAssertNil(EngineGlyph.resolve([lam, alef], for: Array("لا".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([alef, lam], for: Array("لأ".unicodeScalars)))
    }

    func testLogicalMarkOrderAndCompoundVariants() throws {
        let dammatan = try cluster("uni0628", "uni0651064C.sixNine")
        let lastVowelWins = try cluster("uni0628.init", "uni064F.short", "uni0650.lowered")
        let suppressSukun = try cluster("uni0628.fina", "uni0651", "uni0652.leftOpen")
        assertMarks(EngineGlyph.resolve([dammatan, lastVowelWins, suppressSukun], for: Array("ببب".unicodeScalars)), [
            "\u{0651}\u{064C}", "\u{0650}", "\u{0651}"
        ])
    }

    func testUnknownVariantsAndAmbiguousClustersAreRejected() throws {
        XCTAssertNil(EngineGlyph(name: "uni0651064F.unrecognized"))
        XCTAssertNil(EngineGlyph(name: "uni0644.unsupported"))
        let lam = try cluster("uni0644", "uni0644.fina")
        let bareMark = try cluster("uni064E")
        let wrongCover = try cluster("uni064406440647")
        let space = try cluster("space")
        XCTAssertNil(EngineGlyph.resolve([lam], for: Array("ل".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([bareMark], for: Array("ل".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([wrongCover, [], []], for: Array("لفه".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([wrongCover, bareMark, []], for: Array("لله".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([space + bareMark], for: Array(" ".unicodeScalars)))
        XCTAssertNil(EngineGlyph.resolve([], for: Array("ل".unicodeScalars)))
    }

    private func cluster(_ names: String...) throws -> [EngineGlyph] {
        try names.map { try XCTUnwrap(EngineGlyph(name: $0), $0) }
    }

    private func assertMarks(
        _ actual: [[Unicode.Scalar]]?, _ expected: [String], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual?.map { $0.map(\.value) }, expected.map { $0.unicodeScalars.map(\.value) }, file: file, line: line)
    }
}
