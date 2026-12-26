import UIKit
import XCTest

final class LayoutActionTests: XCTestCase {
    private let keys = KeyboardSurfaceKeys(strings: .init())

    func testLettersAndManualMarksAreReachableWithoutPreviewScalars() throws {
        let surface = allKeys(layer: .letters)
        let letters = Set(
            surface.compactMap { key -> String? in
                if case .action(.text(let value)) = key.command,
                    value.unicodeScalars.allSatisfy({ (0x0621...0x064A).contains($0.value) }), value != "ـ"
                {
                    return value
                }
                return nil
            })
        XCTAssertEqual(letters, Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".map { String($0) }))
        for (base, alternative) in [("ا", "أ"), ("و", "ؤ"), ("ي", "ئ"), ("ه", "ة")] {
            let key = try XCTUnwrap(surface.first { $0.command == .action(.text(base)) })
            XCTAssertTrue(key.alternatives.contains { $0.command == .action(.text(alternative)) })
        }

        let marks = try XCTUnwrap(surface.first { $0.id == "key.marks" })
        XCTAssertEqual(marks.command, .action(.mark("\u{064E}")))
        let scalars = marks.alternatives.compactMap { key -> UInt32? in
            if case .action(.mark(let value)) = key.command, value.unicodeScalars.count == 1 {
                XCTAssertTrue(key.title.hasPrefix("◌"))
                return value.unicodeScalars.first?.value
            }
            return nil
        }
        XCTAssertEqual(Set(scalars), Set(UInt32(0x064B)...UInt32(0x0652)).union([0x0670]))
        XCTAssertTrue(marks.alternatives.contains { $0.command == .action(.text("ـ")) })
    }

    func testNumbersSymbolsAndFieldPunctuation() {
        let numberKeys = allKeys(layer: .numbers)
        let symbolKeys = allKeys(layer: .symbols)
        for digit in "١٢٣٤٥٦٧٨٩٠1234567890" {
            XCTAssertTrue(numberKeys.contains { $0.command == .action(.text(String(digit))) })
            XCTAssertTrue(symbolKeys.contains { $0.command == .action(.text(String(digit))) })
        }
        let both = numberKeys + symbolKeys
        for value in ["،", "؛", "؟", "(", ")", "[", "]", "@", "/", ".", "$", "€", "£"] {
            XCTAssertTrue(both.contains { $0.command == .action(.text(value)) }, value)
        }
        XCTAssertTrue(numberKeys.contains { $0.command == .layer(.symbols) })
        XCTAssertTrue(symbolKeys.contains { $0.command == .layer(.letters) })
        XCTAssertEqual(KeyboardSurfaceLayer(keyboardType: .decimalPad), .numbers)
        XCTAssertEqual(KeyboardSurfaceLayer(keyboardType: .emailAddress), .letters)
        let ascii = keys.rows(layer: .numbers, traits: .init(keyboardType: .asciiCapableNumberPad), snapshot: .init())
        XCTAssertEqual(ascii[0].map { $0.title }.joined(), "1234567890")
        let email = allKeys(layer: .letters, traits: .init(keyboardType: .emailAddress))
        let url = allKeys(layer: .letters, traits: .init(keyboardType: .URL))
        XCTAssertEqual(email.first { $0.id == "key.punctuation" }?.command, .action(.text("@")))
        XCTAssertEqual(url.first { $0.id == "key.punctuation" }?.command, .action(.text(".")))
    }

    func testConfirmationRemainsEnabledWhenHostReturnIsDisabled() throws {
        let traits = KeyboardSurfaceTraits(returnKeyType: .send, isReturnKeyEnabled: false)
        let idle = try returnKey(traits: traits, snapshot: .init())
        XCTAssertFalse(idle.isEnabled)
        XCTAssertEqual(idle.command, .action(.returnKey))
        XCTAssertEqual(idle.accessibilityIdentifier, "keyboard.key.return")

        let active = try returnKey(traits: traits, snapshot: .init(mode: .full, revision: 7, hasPendingWord: true))
        XCTAssertTrue(active.isEnabled)
        XCTAssertEqual(active.symbol, "checkmark")
        XCTAssertEqual(active.command, .action(.confirmPending(revision: 7)))
        XCTAssertEqual(active.accessibilityIdentifier, "keyboard.key.confirm")
    }

    func testCandidatesDeduplicateExactBytesRetainModeAndCaptureRevision() throws {
        var snapshot = KeyboardSurfaceSnapshot(
            mode: .internalOnly, revision: 19, hasPendingWord: true,
            candidates: [
                .init(mode: .full, text: "كَتَب"),
                .init(mode: .internalOnly, text: "كَتَب"),
                .init(mode: .literal, text: "كتب"),
            ]
        )
        let before = keys.strip(snapshot: snapshot, localeDirection: .leftToRight)
        let selected = try XCTUnwrap(before.first)
        XCTAssertTrue(selected.isSelected)
        XCTAssertEqual(selected.command, .action(.acceptCandidate(mode: .internalOnly, revision: 19)))
        XCTAssertEqual(before.count, 3)
        XCTAssertEqual(before.last?.command, .showModes)

        snapshot.revision += 1
        let after = keys.strip(snapshot: snapshot, localeDirection: .leftToRight)
        XCTAssertEqual(after.first?.command, .action(.acceptCandidate(mode: .internalOnly, revision: 20)))
        XCTAssertEqual(selected.command, .action(.acceptCandidate(mode: .internalOnly, revision: 19)))

        snapshot.candidates = [
            .init(mode: .internalOnly, text: "ب\u{0651}\u{064E}"),
            .init(mode: .full, text: "ب\u{064E}\u{0651}"),
        ]
        let scalarDistinct = keys.strip(snapshot: snapshot, localeDirection: .leftToRight)
        XCTAssertEqual(scalarDistinct.count, 3)
        let idle = keys.strip(snapshot: .init(), localeDirection: .leftToRight)
        XCTAssertEqual(idle.filter(\.isSelected).map(\.command), [.action(.selectMode(.literal))])
    }

    func testOutOfOrderReleaseAndCancellationKeepTouchDownOrder() {
        var order = KeyboardTouchOrder<Int, KeyboardSurfaceAction>()
        order.begin(1)
        order.begin(2)
        order.finish(2, action: .text("ت"))
        XCTAssertNil(order.next())
        order.finish(1, action: .text("ك"))
        XCTAssertEqual(order.next(), .text("ك"))
        XCTAssertEqual(order.next(), .text("ت"))
        XCTAssertNil(order.next())

        order.begin(3)
        order.begin(4)
        order.finish(4, action: .space)
        order.finish(3, action: nil)
        XCTAssertEqual(order.next(), .space)
    }

    func testSessionCancellationDiscardsLiftedTapAndAnyLateRelease() {
        var order = KeyboardTouchOrder<Int, KeyboardSurfaceAction>()
        order.begin(1)
        order.begin(2)
        order.finish(2, action: .text("ت"))
        order.cancelAll()
        order.finish(1, action: .text("ك"))
        XCTAssertNil(order.next())
        order.begin(3)
        order.finish(3, action: .delete)
        XCTAssertEqual(order.next(), .delete)
        XCTAssertNil(order.next())
    }

    func testSpaceScrubRetainsRemainderAndAccountsForDirection() {
        var scrub = KeyboardSpaceScrub(x: 100)
        XCTAssertEqual(scrub.offset(to: 108, direction: .leftToRight), 0)
        XCTAssertEqual(scrub.offset(to: 119, direction: .leftToRight), 2)
        XCTAssertEqual(scrub.x, 118)
        XCTAssertEqual(scrub.offset(to: 107, direction: .leftToRight), -1)
        XCTAssertEqual(scrub.x, 109)
        XCTAssertEqual(scrub.offset(to: 127, direction: .rightToLeft), -2)
        XCTAssertEqual(scrub.offset(to: 118, direction: .rightToLeft), 1)
    }

    func testRootExposesSystemGlobeAndAccessibleConfirmation() async throws {
        try await MainActor.run {
            let view = KeyboardSurfaceView()
            XCTAssertTrue(view.systemGlobeButton.isHidden)
            var emitted: [KeyboardSurfaceAction] = []
            view.onAction = { emitted.append($0) }
            view.update(
                snapshot: .init(
                    mode: .full, revision: 5, hasPendingWord: true,
                    candidates: [.init(mode: .full, text: "كَتَبَ")]),
                traits: .init(needsInputModeSwitchKey: true, returnKeyType: .send, isReturnKeyEnabled: false))
            view.layoutIfNeeded()

            let buttons = try XCTUnwrap(view.accessibilityElements as? [UIButton])
            XCTAssertEqual(buttons.filter { $0 === view.systemGlobeButton }.count, 1)
            XCTAssertFalse(view.systemGlobeButton.isHidden)
            let confirm = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier == "keyboard.key.confirm" })
            XCTAssertTrue(confirm.isEnabled)
            XCTAssertTrue(confirm.accessibilityTraits.contains(.keyboardKey))
            XCTAssertTrue(confirm.accessibilityActivate())
            XCTAssertEqual(emitted, [.confirmPending(revision: 5)])
        }
    }

    private func allKeys(layer: KeyboardSurfaceLayer, traits: KeyboardSurfaceTraits = .init())
        -> [KeyboardControlSpec]
    {
        keys.rows(layer: layer, traits: traits, snapshot: .init()).flatMap { $0 }.flatMap { [$0] + $0.alternatives }
    }

    private func returnKey(traits: KeyboardSurfaceTraits, snapshot: KeyboardSurfaceSnapshot) throws
        -> KeyboardControlSpec
    {
        try XCTUnwrap(keys.rows(layer: .letters, traits: traits, snapshot: snapshot).last?.last)
    }
}
