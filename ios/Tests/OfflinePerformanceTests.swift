import Foundation
import XCTest

/// Profile the real bundled providers. These are cold provider loads, not OS launches.
/// Run separately from correctness tests to avoid mixing performance distributions.
final class OfflinePerformanceTests: XCTestCase {
    private func sample<Result>(_ work: () throws -> Result) rethrows -> (Result, Double) {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = try work()
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        return (result, Double(elapsed) / 1_000_000)
    }

    private func measureSurface(editor: Bool) throws {
        let name = editor ? "editor" : "keyboard"
        let text = editor
            ? Array(repeating: "كَتَبَ الطالب الدرس في كتابه", count: 50).joined(separator: "، ")
            : "إلى بيت الطالب"
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "ArabicScorer", withExtension: "bin"))
        let count = editor ? 250 : 3
        XCTAssertEqual(text.split(separator: " ").count, count)
        typealias Providers = (TashkeelEngine, ArabicScorer, ArabicProviders?, ArabicSentence?)
        func make() throws -> Providers {
            let engine: TashkeelEngine
            if editor, let face = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
                engine = try XCTUnwrap(TashkeelEngine.contextual(url: face))
            } else {
                engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
            }
            let model = try XCTUnwrap(ArabicScorer(url: url))
            let pack = editor ? try XCTUnwrap(ArabicProviders()) : nil
            let keyboard = editor ? nil : ArabicProviders.keyboard()
            if !editor { XCTAssertEqual(keyboard != nil, ArabicProviders.keyboardPin != nil) }
            return (engine, model, pack, keyboard)
        }
        func invoke(_ providers: Providers) throws {
            let (engine, model, pack, keyboard) = providers
            if editor {
                let result = try XCTUnwrap(engine.analyze(text, scorer: model, sentence: pack?.sentence,
                                                          selection: pack?.selection, syntax: pack?.syntax))
                XCTAssertEqual(result.words.count, count)
                XCTAssertTrue(result.modelAvailable && result.referenceAvailable)
            } else {
                let result = try XCTUnwrap(engine.keyboardForms(for: text, scorer: model, predictor: keyboard))
                XCTAssertTrue(result.full.hasSuffix("بِ"))
            }
        }
        var cold = [Double](), warm = [Double]()
        for _ in 0..<30 {
            cold.append(try sample { try autoreleasepool { try invoke(make()) } }.1)
        }
        let providers = try make()
        for _ in 0..<1_000 {
            warm.append(try sample { try autoreleasepool { try invoke(providers) } }.1)
        }
        let p95 = warm.sorted()[949]
        let target = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "unspecified"
        let summary: [String: Any] = [
            "surface": name, "target": target, "words": count, "cold_ms": cold, "warm_ms": warm,
            "load": "cold providers within test host", "p95_ms": p95
        ]
        let data = try JSONSerialization.data(withJSONObject: summary, options: .sortedKeys)
        let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.json")
        attachment.name = "Timing-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        print("Provider timing \(name) on \(target), warm p95 \(p95) ms")
        XCTAssertLessThanOrEqual(p95, editor ? 1_000 : 50)
    }

    func testKeyboardLatency() throws { try measureSurface(editor: false) }
    func testEditorLatency() throws { try measureSurface(editor: true) }
}
