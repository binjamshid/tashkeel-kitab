import UIKit
import XCTest

final class LayoutPadKeysTests: XCTestCase {
    private let keys = KeyboardSurfaceKeys(strings: .init())

    func testPadPagesUseFiveRowsAndStableUniqueControlIdentifiers() {
        for layer in [
            KeyboardSurfaceLayer.letters, .arabicShift, .latin, .latinShift, .numbers, .symbols,
        ] {
            for needsGlobe in [false, true] {
                let traits = KeyboardSurfaceTraits(needsInputModeSwitchKey: needsGlobe)
                let rows = keys.padRows(layer: layer, traits: traits, snapshot: .init())
                XCTAssertEqual(rows.map(\.count), [14, 14, 13, 13, 6])
                let controls = rows.flatMap { $0 }
                XCTAssertEqual(Set(controls.map(\.id)).count, controls.count)
                XCTAssertEqual(Set(controls.map(\.accessibilityIdentifier)).count, controls.count)
                XCTAssertEqual(rows, keys.padRows(layer: layer, traits: traits, snapshot: .init()))
                XCTAssertEqual(rows[0].last?.id, "key.delete")
                XCTAssertEqual(rows[1].first?.command, .action(.text("\t")))
                XCTAssertEqual(rows[1].last?.id, "key.return")
                XCTAssertEqual(rows[3].first?.id, "key.shift.left")
                XCTAssertEqual(rows[3].last?.id, "key.shift.right")
                XCTAssertEqual(rows[4][0].id, needsGlobe ? "key.globe" : "key.marks")
                XCTAssertEqual(rows[4][0].command, needsGlobe ? .globe : .action(.mark("\u{064B}")))
                XCTAssertEqual(rows[4][2].command, .layer(.emoji(0)))
                XCTAssertEqual(rows[4][3].id, "key.space")
                XCTAssertEqual(rows[4][3].command, .action(.space))
                XCTAssertEqual(rows[4][5].command, .action(.dismissKeyboard))
            }
        }
        XCTAssertTrue(keys.padRows(layer: .emoji(0), traits: .init(), snapshot: .init()).isEmpty)
    }

    func testArabicPhysicalRowsMatchThePortraitAndLandscapeInventories() {
        let rows = keys.padRows(layer: .letters, traits: .init(), snapshot: .init())
        XCTAssertEqual(textValues(rows[0]), Array("§١٢٣٤٥٦٧٨٩٠-=").map(String.init))
        XCTAssertEqual(textValues(Array(rows[1].dropFirst().dropLast())), Array("ضصثقفغعهخحجة").map(String.init))
        XCTAssertEqual(textValues(rows[2]), Array("شسيبلاتنمك؛\\").map(String.init))
        XCTAssertEqual(textValues(rows[3]), Array("ـظطذدزرو،./").map(String.init))
        XCTAssertEqual(rows[2].first?.command, .layer(.latin))
        XCTAssertEqual(rows[2].first { $0.command == .action(.text("ك")) }?.accessibilityIdentifier,
                       "keyboard.key.text.643")
        XCTAssertEqual(rows[3].first?.command, .layer(.arabicShift))
        XCTAssertEqual(rows[3].last?.command, .layer(.arabicShift))
    }

    func testArabicFlicksAndShiftRouteMarksAndMirroredPunctuation() throws {
        let rows = keys.padRows(layer: .letters, traits: .init(needsInputModeSwitchKey: true), snapshot: .init())
        let shifted = keys.padRows(layer: .arabicShift, traits: .init(), snapshot: .init())
        let observed: [(String, String, KeyboardSurfaceAction)] = [
            ("٥", "٪", .text("٪")),
            ("٩", "(", .text(")")),
            ("٠", ")", .text("(")),
            ("ض", "◌َ", .mark("\u{064E}")),
            ("ص", "◌ً", .mark("\u{064B}")),
            ("ث", "◌ِ", .mark("\u{0650}")),
            ("ق", "◌ٍ", .mark("\u{064D}")),
            ("ف", "◌ُ", .mark("\u{064F}")),
            ("غ", "◌ٌ", .mark("\u{064C}")),
            ("ع", "◌ْ", .mark("\u{0652}")),
            ("ه", "◌ّ", .mark("\u{0651}")),
            ("خ", "[", .text("]")),
            ("ش", "«", .text("»")),
            ("ي", "ى", .text("ى")),
            ("ا", "آ", .text("آ")),
            ("ن", "٫", .text("٫")),
            ("م", "٬", .text("٬")),
            ("د", "ء", .text("ء")),
            ("ز", "أ", .text("أ")),
            ("ر", "إ", .text("إ")),
            ("و", "ؤ", .text("ؤ")),
            ("/", "؟", .text("؟")),
        ]
        for (base, hint, action) in observed {
            let key = try XCTUnwrap(rows.flatMap { $0 }.first { $0.command == .action(.text(base)) })
            XCTAssertEqual(key.secondary, hint, base)
            XCTAssertEqual(key.flickAction, action, base)
            XCTAssertTrue(key.alternatives.contains { $0.command == .action(action) }, base)
            XCTAssertTrue(shifted.flatMap { $0 }.contains { $0.command == .action(action) }, base)
        }
        XCTAssertEqual(
            shifted[1].dropFirst().prefix(8).map(\.command),
            ["\u{064E}", "\u{064B}", "\u{0650}", "\u{064D}", "\u{064F}", "\u{064C}", "\u{0652}", "\u{0651}"]
                .map { .action(.mark($0)) })
        XCTAssertEqual(shifted[3].first?.command, .layer(.letters))
    }

    func testArabicBaseLettersMarksAndBothDigitSetsRemainReachableWithGlobe() {
        let rows = keys.padRows(layer: .letters, traits: .init(needsInputModeSwitchKey: true), snapshot: .init())
        let controls = rows.flatMap { $0 }
        let actions = controls.flatMap { key in
            ([key] + key.alternatives).compactMap { option -> KeyboardSurfaceAction? in
                if case .action(let action) = option.command { return action }
                return nil
            } + [key.flickAction].compactMap { $0 }
        }
        let text = Set(actions.compactMap { action -> String? in
            if case .text(let value) = action { return value }
            return nil
        })
        let marks = Set(actions.compactMap { action -> String? in
            if case .mark(let value) = action { return value }
            return nil
        })
        let expectedBases = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".map(String.init))
        XCTAssertEqual(expectedBases.count, 36)
        XCTAssertTrue(expectedBases.isSubset(of: text))
        XCTAssertTrue(Set("1234567890١٢٣٤٥٦٧٨٩٠".map(String.init)).isSubset(of: text))
        let expectedMarks = (0x064B...0x0652).compactMap { Unicode.Scalar($0).map(String.init) }
        XCTAssertEqual(marks, Set(expectedMarks + ["\u{0670}"]))
        XCTAssertTrue(text.isDisjoint(with: marks))
        XCTAssertFalse(text.contains { value in
            value.unicodeScalars.contains { [0x061C, 0x200E, 0x200F, 0x25CC].contains($0.value) }
        })
    }

    func testLatinAndNumericLayersExposeTheirExpectedTransitions() {
        let latin = keys.padRows(layer: .latin, traits: .init(), snapshot: .init())
        let uppercase = keys.padRows(layer: .latinShift, traits: .init(), snapshot: .init())
        XCTAssertEqual(textValues(Array(latin[1].dropFirst().dropLast())), Array("qwertyuiop[]").map(String.init))
        XCTAssertEqual(textValues(Array(uppercase[1].dropFirst().dropLast())), Array("QWERTYUIOP{}").map(String.init))
        XCTAssertEqual(latin[2].first?.command, .layer(.letters))
        XCTAssertEqual(latin[3].first?.command, .layer(.latinShift))
        XCTAssertEqual(uppercase[3].last?.command, .layer(.latin))

        let numbers = keys.padRows(layer: .numbers, traits: .init(), snapshot: .init())
        let symbols = keys.padRows(layer: .symbols, traits: .init(), snapshot: .init())
        XCTAssertEqual(textValues(numbers[0]), Array("§١٢٣٤٥٦٧٨٩٠٫٬").map(String.init))
        XCTAssertEqual(textValues(Array(numbers[1].dropFirst().dropLast())),
                       ["[", "]", "{", "}", "#", "٪", "^", "*", "+", "=", "\\", "|"])
        XCTAssertEqual(numbers[3].first?.command, .layer(.symbols))
        XCTAssertEqual(symbols[3].last?.command, .layer(.numbers))
        for (rows, target) in [(latin, KeyboardSurfaceLayer.numbers), (numbers, .letters), (symbols, .letters)] {
            XCTAssertEqual(rows[4][1].command, .layer(target))
            XCTAssertEqual(rows[4][4].command, .layer(target))
            XCTAssertNotEqual(rows[4][1].id, rows[4][4].id)
        }
        let ascii = keys.padRows(layer: .numbers, traits: .init(keyboardType: .asciiCapableNumberPad), snapshot: .init())
        XCTAssertEqual(textValues(ascii[0]), Array("§1234567890٫٬").map(String.init))
    }

    func testPadReturnPreservesHostEnablementAndPendingConfirmation() {
        let traits = KeyboardSurfaceTraits(returnKeyType: .send, isReturnKeyEnabled: false)
        let idle = keys.padRows(layer: .letters, traits: traits, snapshot: .init())
        let pending = keys.padRows(layer: .letters, traits: traits, snapshot: .init(revision: 12, hasPendingWord: true))
        XCTAssertEqual(idle[1].last?.command, .action(.returnKey))
        XCTAssertEqual(idle[1].last?.isEnabled, false)
        XCTAssertEqual(pending[1].last?.id, "key.return")
        XCTAssertEqual(pending[1].last?.command, .action(.confirmPending(revision: 12)))
        XCTAssertEqual(pending[1].last?.isEnabled, true)
    }

    func testReturnStepGivesTheNeighborAFullColumnAndKeepsBothReturnTargets() throws {
        for width in [CGFloat(1024), 1366] {
            let base = KeyboardSurfaceViewport(bounds: CGRect(x: 0, y: 0, width: width, height: 1),
                safeAreaInsets: .zero, idiom: .pad, isLandscape: width > 1100, scale: 2)
            let viewport = KeyboardSurfaceViewport(
                bounds: CGRect(x: 0, y: 0, width: width, height: base.preferredHeight),
                safeAreaInsets: .zero, idiom: .pad, isLandscape: width > 1100, scale: 2)
            for pending in [false, true] {
                let rows = keys.padRows(layer: .letters, traits: .init(),
                                        snapshot: .init(revision: 3, hasPendingWord: pending))
                let layout = KeyboardSurfaceLayout(viewport: viewport, strip: [], rows: rows)
                let enter = try XCTUnwrap(layout.slot(id: "key.return"))
                let neighbor = try XCTUnwrap(layout.rows[2].last)
                let unit = width / 14.5
                XCTAssertEqual(neighbor.target.width, unit, accuracy: 0.5)
                XCTAssertEqual(neighbor.target.maxX, width - 0.75 * unit, accuracy: 0.5)
                let seam = neighbor.target.minY
                let insetX = width - 0.875 * unit
                let expected: KeyboardControlCommand = pending
                    ? .action(.confirmPending(revision: 3)) : .action(.returnKey)
                XCTAssertEqual(enter.key.command, expected)
                XCTAssertEqual(layout.key(at: CGPoint(x: insetX, y: seam - 1), inStrip: false)?.command, expected)
                XCTAssertEqual(layout.key(at: CGPoint(x: insetX, y: seam + 1), inStrip: false)?.command,
                               .action(.text("\\")))
                XCTAssertEqual(layout.key(at: CGPoint(x: width - 3, y: neighbor.target.midY),
                                          inStrip: false)?.command, expected)
            }
        }
    }

    func testTabletFunctionSymbolsFollowThePhysicalAlphabet() {
        let arabic = keys.padRows(layer: .letters, traits: .init(), snapshot: .init())
        XCTAssertEqual(arabic[0].last?.symbol, "delete.right")
        XCTAssertEqual(arabic[1].last?.symbol, "return.right")
        XCTAssertEqual(arabic[4][1].title, "١٢٣؟.")
        XCTAssertEqual(arabic[4][4].title, arabic[4][1].title)
        let latin = keys.padRows(layer: .latin, traits: .init(), snapshot: .init())
        XCTAssertEqual(latin[0].last?.symbol, "delete.left")
        XCTAssertEqual(latin[1].last?.symbol, "return")
        let composing = keys.padRows(layer: .latin, traits: .init(), snapshot: .init(hasPendingWord: true))
        XCTAssertEqual(composing[1].last?.symbol, "checkmark")
    }

    func testMeasuredTabletGeometryHasOneHitPerPointAndTallReturn() throws {
        for width in [CGFloat(600), 768, 1024, 1366] {
            let initial = KeyboardSurfaceViewport(bounds: CGRect(x: 0, y: 0, width: width, height: 1),
                safeAreaInsets: .zero, idiom: .pad, isLandscape: width > 1100, scale: 2)
            let viewport = KeyboardSurfaceViewport(
                bounds: CGRect(x: 0, y: 0, width: width, height: initial.preferredHeight),
                safeAreaInsets: .zero, idiom: .pad, isLandscape: width > 1100, scale: 2)
            let rows = keys.padRows(layer: .letters, traits: .init(needsInputModeSwitchKey: true), snapshot: .init())
            let layout = KeyboardSurfaceLayout(viewport: viewport, strip: [], rows: rows)
            let all = layout.rows.flatMap { $0 }
            for row in layout.rows {
                let midY = try XCTUnwrap(row.first).target.midY
                for x in stride(from: CGFloat(0.25), to: width, by: 2) {
                    let point = CGPoint(x: x, y: midY)
                    XCTAssertEqual(all.filter { $0.contains(point) }.count, 1)
                    XCTAssertNotNil(layout.key(at: point, inStrip: false))
                }
            }
            let enter = try XCTUnwrap(layout.slot(id: "key.return"))
            XCTAssertEqual(enter.target.height, viewport.padPitch * 2, accuracy: 0.5)
            XCTAssertEqual(layout.rows[1][1].target.midX, width * 2 / 14.5, accuracy: 0.5)
            XCTAssertEqual(layout.rows[2][1].target.midX, width * 2.25 / 14.5, accuracy: 0.5)
            XCTAssertEqual(layout.rows[4][3].target.midX, width / 2, accuracy: 0.5)
            if width == 1024 { XCTAssertEqual(viewport.padPitch, 68) }
            if width == 1366 { XCTAssertEqual(viewport.padPitch, 88) }
        }
    }

    private func textValues(_ row: [KeyboardControlSpec]) -> [String] {
        row.compactMap { key in
            if case .action(.text(let text)) = key.command { return text }
            return nil
        }
    }
}
