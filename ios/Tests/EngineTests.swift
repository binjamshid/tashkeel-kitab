import Foundation
import XCTest

final class EngineTests: XCTestCase {
    private static let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

    static let fontURL = resource(
        "TashkeelKitab", fileExtension: "ttf", subdirectory: nil,
        fallback: directory.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("dist/TashkeelKitab.ttf")
    )

    private static let engine = TashkeelEngine(fontURL: fontURL)

    func testPinnedCoreTextPredictions() throws {
        let engine = try XCTUnwrap(Self.engine)
        let fixture = try Self.fixture()
        XCTAssertEqual(fixture.fontSHA256, "2968c37f4a56bc026bb657ad56750a98936c0f1ba5459d771e76f4742aaf9a37")
        XCTAssertGreaterThanOrEqual(fixture.cases.count, 15)

        var positivePredictions = 0
        for sample in fixture.cases {
            let forms = try XCTUnwrap(engine.forms(for: sample.raw), sample.raw)
            assertExact(forms.text(for: .literal), sample.raw)
            assertExact(forms.text(for: .full), sample.full)
            assertExact(forms.text(for: .internalOnly), sample.internalOnly)
            assertExact(forms.text(for: .internalOnly), sample.stylisticSet01)
            if !forms.full.utf8.elementsEqual(sample.raw.utf8) { positivePredictions += 1 }

            let repeatedFull = try XCTUnwrap(engine.forms(for: forms.full), sample.raw)
            assertExact(repeatedFull.full, forms.full)
            let repeatedInternal = try XCTUnwrap(engine.forms(for: forms.internalOnly), sample.raw)
            assertExact(repeatedInternal.internalOnly, forms.internalOnly)
        }
        XCTAssertGreaterThan(positivePredictions, 10)
    }

    func testPinnedLogicalGlyphTracesResolveToOracle() throws {
        for sample in try Self.fixture().cases {
            let plain = Array(sample.raw.unicodeScalars)
            var clusters = Array(repeating: [EngineGlyph](), count: plain.count)
            for entry in sample.logicalGlyphs {
                let fields = entry.split(separator: "@", maxSplits: 1)
                XCTAssertEqual(fields.count, 2)
                let offset = try XCTUnwrap(fields.last.flatMap { Int($0) }, entry)
                XCTAssertTrue(clusters.indices.contains(offset), entry)
                guard clusters.indices.contains(offset) else { continue }
                let glyph = try XCTUnwrap(EngineGlyph(name: String(fields[0])), entry)
                clusters[offset].append(glyph)
            }
            let marks = try XCTUnwrap(EngineGlyph.resolve(clusters, for: plain), sample.raw)
            var output = ""
            for (base, suffix) in zip(plain, marks) {
                output.unicodeScalars.append(base)
                output.unicodeScalars.append(contentsOf: suffix)
            }
            assertExact(output, sample.full)
        }
    }

    func testOrdinarySpacesPreserveLayoutAndAllowContext() throws {
        let engine = try XCTUnwrap(Self.engine)
        let forms = try XCTUnwrap(engine.forms(for: "  السلام   عليكم  "))
        assertExact(forms.raw, "  السلام   عليكم  ")
        assertExact(forms.full, "  اَلسَّلَامُ   عَلَيْكُمْ  ")
        assertExact(forms.internalOnly, "  اَلسَّلَام   عَلَيْكُم  ")
        let standalone = try XCTUnwrap(engine.forms(for: "السلام"))
        assertExact(standalone.full, "السَّلَامِ")
    }

    func testProtectedGraphemesAndSeparatorsAreExactContextBarriers() throws {
        let engine = try XCTUnwrap(Self.engine)
        let protected = [
            "\r\n", "،", "\t", "\u{00A0}", "١٢٣", "👨‍👩‍👧", "e\u{0301}",
            "\u{200F}", "\u{2066}\u{2069}", "ـ", "ٱ", "ﷲ", "ب\u{200D}", "ت\u{200C}",
            "ب\u{FE0F}", "ع\u{06E2}", "ا\u{0654}", "ا\u{0653}", "و\u{0654}"
        ]
        let fixture = try Self.fixture()
        let right = try XCTUnwrap(fixture.cases.first { $0.raw.utf8.elementsEqual("عليكم".utf8) })

        for barrier in protected {
            let raw = "السلام" + barrier + "عليكم"
            let forms = try XCTUnwrap(engine.forms(for: raw))
            assertExact(forms.raw, raw)
            assertExact(forms.full, "السَّلَامِ" + barrier + right.full)
            assertExact(forms.internalOnly, "السَّلَام" + barrier + right.internalOnly)
        }

        let malformed = "\u{064E}\u{0651}\u{200D}\r\n\u{0652}\u{2067}\u{200C}"
        let forms = try XCTUnwrap(engine.forms(for: malformed))
        for mode in VowelMode.allCases { assertExact(forms.text(for: mode), malformed) }
    }

    func testManualMarksPreserveOrderDuplicatesAndFinalEndings() throws {
        let engine = try XCTUnwrap(Self.engine)
        let input = "ا\u{064F}\u{0651}\u{064F}لسلام\u{0652}\u{064B}"
        let expected = "ا\u{064F}\u{0651}\u{064F}لس\u{0651}\u{064E}ل\u{064E}ام\u{0652}\u{064B}"
        let forms = try XCTUnwrap(engine.forms(for: input))
        assertExact(forms.raw, input)
        assertExact(forms.full, expected)
        assertExact(forms.internalOnly, expected)

        let manualDagger = try XCTUnwrap(engine.forms(for: "ه\u{0670}ذا"))
        assertExact(manualDagger.full, "ه\u{0670}ذ\u{064E}ا")
        let manualLam = try XCTUnwrap(engine.forms(for: "لل\u{0652}ه"))
        assertExact(manualLam.full, "ل\u{0650}ل\u{0652}ه\u{0650}")
        assertExact(manualLam.internalOnly, "ل\u{0650}ل\u{0652}ه")
    }

    func testFinalInferredShaddaRemainsInInternalForm() throws {
        let engine = try XCTUnwrap(Self.engine)
        // Check the upstream prediction separately from an intentional, manually supplied fatha.
        let oracle = try XCTUnwrap(Self.fixture().cases.first { $0.raw == "اللهم صل" })
        let predicted = try XCTUnwrap(engine.forms(for: oracle.raw))
        assertExact(predicted.full, oracle.full)
        assertExact(predicted.internalOnly, oracle.internalOnly)
        let forms = try XCTUnwrap(engine.forms(for: "اللهم صَل"))
        assertExact(forms.full, "اَللَّٰهُمَّ صَلْ")
        assertExact(forms.internalOnly, "اَللَّٰهُمّ صَل")
    }

    func testFormsEqualityUsesRawBytes() {
        let shaddaFirst = "س\u{0651}\u{064E}"
        let fathaFirst = "س\u{064E}\u{0651}"
        XCTAssertEqual(shaddaFirst, fathaFirst)
        XCTAssertNotEqual(
            VocalizedForms(raw: shaddaFirst, full: "س", internalOnly: "س"),
            VocalizedForms(raw: fathaFirst, full: "س", internalOnly: "س")
        )
        XCTAssertNotEqual(
            VocalizedForms(raw: "س", full: shaddaFirst, internalOnly: "س"),
            VocalizedForms(raw: "س", full: fathaFirst, internalOnly: "س")
        )
    }

    func testUTF16LimitAndEmptyInput() throws {
        let engine = try XCTUnwrap(Self.engine)
        let maxLength = String(repeating: "🙂", count: 2_048)
        let accepted = try XCTUnwrap(engine.forms(for: maxLength))
        for mode in VowelMode.allCases { assertExact(accepted.text(for: mode), maxLength) }
        let prefix = String(repeating: "x", count: 4_090)
        let acceptedWithPrediction = try XCTUnwrap(engine.forms(for: prefix + "الكتاب"))
        assertExact(acceptedWithPrediction.full, prefix + "الْكِتَابِ")
        XCTAssertNil(engine.forms(for: maxLength + "ب"))
        XCTAssertNil(engine.forms(for: String(repeating: "ب", count: 4_097)))
        XCTAssertEqual(engine.forms(for: ""), VocalizedForms(raw: "", full: "", internalOnly: ""))
    }

    func testMissingTruncatedAndChangedFontsAreRejected() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        XCTAssertNil(TashkeelEngine(fontURL: nil))
        let url = folder.appendingPathComponent("TashkeelKitab.ttf")
        XCTAssertNil(TashkeelEngine(fontURL: url))
        let fontURL = try XCTUnwrap(Self.fontURL)
        var data = try Data(contentsOf: fontURL)
        try Data(data.prefix(1024)).write(to: url)
        XCTAssertNil(TashkeelEngine(fontURL: url))
        data[data.index(before: data.endIndex)] ^= 0xff
        try data.write(to: url)
        XCTAssertNil(TashkeelEngine(fontURL: url))
    }

    func testReportsFontLoadAndWarmShortWordTimings() throws {
        let fontURL = try XCTUnwrap(Self.fontURL)
        let loadStart = DispatchTime.now().uptimeNanoseconds
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: fontURL))
        let loadMS = Double(DispatchTime.now().uptimeNanoseconds - loadStart) / 1_000_000
        let words = ["الكتاب", "السلام", "لله", "أفاستكتبناها", "ظغثصز", "مسؤول"]
        for word in words { _ = try XCTUnwrap(engine.forms(for: word)) }

        var times: [Double] = []
        for _ in 0..<20 {
            for word in words {
                let start = DispatchTime.now().uptimeNanoseconds
                let result = engine.forms(for: word)
                times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                XCTAssertNotNil(result)
            }
        }
        times.sort()
        let p50 = times[(times.count - 1) / 2]
        let p95 = times[Int((Double(times.count) * 0.95).rounded(.up)) - 1]
        print(String(format: "Tashkeel font load %.3f ms, warm p50 %.3f ms, warm p95 %.3f ms", loadMS, p50, p95))
    }

    private struct PredictionFixture: Decodable {
        let fontSHA256: String
        let cases: [Prediction]
    }

    private struct Prediction: Decodable {
        let raw: String
        let full: String
        let internalOnly: String
        let stylisticSet01: String
        let logicalGlyphs: [String]
    }

    private static func fixture() throws -> PredictionFixture {
        let url = try XCTUnwrap(resource(
            "EnginePredictions", fileExtension: "json", subdirectory: "Fixtures",
            fallback: directory.appendingPathComponent("Fixtures/EnginePredictions.json")
        ))
        return try JSONDecoder().decode(PredictionFixture.self, from: Data(contentsOf: url))
    }

    private static func resource(
        _ name: String, fileExtension: String, subdirectory: String?, fallback: URL
    ) -> URL? {
        let bundle = Bundle(for: Self.self)
        if let url = bundle.url(forResource: name, withExtension: fileExtension, subdirectory: subdirectory)
            ?? bundle.url(forResource: name, withExtension: fileExtension) {
            return url
        }
        return FileManager.default.fileExists(atPath: fallback.path) ? fallback : nil
    }

    private func assertExact(_ actual: String, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.unicodeScalars.map(\.value), expected.unicodeScalars.map(\.value), file: file, line: line)
        XCTAssertEqual(Array(actual.utf8), Array(expected.utf8), file: file, line: line)
    }
}
