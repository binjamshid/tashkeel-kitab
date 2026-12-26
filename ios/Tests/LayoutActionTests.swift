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
        var order = KeyboardTouchOrder<KeyboardSurfaceAction>()
        let first = order.begin()
        let second = order.begin()
        order.finish(second, action: .text("ت"))
        XCTAssertNil(order.next())
        order.finish(first, action: .text("ك"))
        XCTAssertEqual(order.next(), .text("ك"))
        XCTAssertEqual(order.next(), .text("ت"))
        XCTAssertNil(order.next())

        let cancelled = order.begin()
        let space = order.begin()
        order.finish(space, action: .space)
        order.finish(cancelled, action: nil)
        XCTAssertEqual(order.next(), .space)
    }

    func testSessionCancellationDiscardsLiftedTapAndAnyLateRelease() {
        var order = KeyboardTouchOrder<KeyboardSurfaceAction>()
        let held = order.begin()
        let lifted = order.begin()
        order.finish(lifted, action: .text("ت"))
        order.cancelAll()
        let fresh = order.begin()
        order.finish(held, action: .text("ك"))
        XCTAssertNil(order.next())
        order.finish(fresh, action: .delete)
        XCTAssertEqual(order.next(), .delete)
        XCTAssertNil(order.next())
    }

    @MainActor
    func testRecycledTouchIdentityDoesNotBlockFollowingTaps() async throws {
        let view = KeyboardSurfaceView()
        var emitted: [KeyboardSurfaceAction] = []
        view.captureAction = { { emitted.append($0) } }
        view.layoutIfNeeded()
        let firstTouch = NSObject()
        let first = ObjectIdentifier(firstTouch)
        let reusedTouch = NSObject()
        let reused = ObjectIdentifier(reusedTouch)
        let kaf = try button("keyboard.key.text.643", in: view).center
        let ta = try button("keyboard.key.text.62a", in: view).center
        let space = try button("keyboard.key.space", in: view).center

        view.beginTouch(id: first, at: kaf)
        view.beginTouch(id: reused, at: ta)
        view.endTouches([(reused, ta)])
        view.beginTouch(id: reused, at: kaf)
        view.endTouches([(reused, kaf)])
        XCTAssertTrue(emitted.isEmpty)
        view.endTouches([(first, kaf)])
        view.beginTouch(id: reused, at: space)
        view.endTouches([(reused, space)])
        XCTAssertEqual(emitted, [.text("ك"), .text("ت"), .text("ك"), .space])
        withExtendedLifetime((firstTouch, reusedTouch)) {}
    }

    @MainActor
    func testHeldReviewDiscardsQueuedTapsAndShieldsKeysAndGlobeUntilClosed() async throws {
        let view = KeyboardSurfaceView()
        var emitted: [KeyboardSurfaceAction] = []
        view.captureAction = { { emitted.append($0) } }
        view.onAction = { emitted.append($0) }
        let traits = KeyboardSurfaceTraits(needsInputModeSwitchKey: true)
        view.update(snapshot: .init(revision: 7, candidates: [.init(mode: .full, text: "كَتَبَ")]), traits: traits)
        view.layoutIfNeeded()
        let candidate = try button("keyboard.candidate.full", in: view)
        let space = try button("keyboard.key.space", in: view).center
        let otherKeys = try [
            "keyboard.key.delete", "keyboard.key.return", "keyboard.key.text.643", "keyboard.key.space",
        ].map {
            try button($0, in: view)
        }
        let nativeGlobe = view.systemGlobeButton
        let globeProbe = GlobeActionProbe()
        nativeGlobe.addTarget(globeProbe, action: #selector(GlobeActionProbe.didSend), for: .touchUpInside)

        let contacts = (0..<8).map { _ in NSObject() }
        let ids = contacts.map(ObjectIdentifier.init)
        view.beginTouch(id: ids[0], at: space)
        view.beginTouch(id: ids[1], at: otherKeys[0].center)
        // Space has entered its hold phase. The Delete repeat is waiting behind it.
        try await Task.sleep(for: .milliseconds(520))
        view.beginTouch(id: ids[2], at: candidate.center)
        for (id, key) in zip(ids.dropFirst(3), otherKeys) {
            view.beginTouch(id: id, at: key.center)
            view.endTouches([(id, key.center)])
        }
        XCTAssertTrue(emitted.isEmpty)
        try await Task.sleep(for: .milliseconds(500))

        let overlay = try visibleSubview("keyboard.candidate.review", in: view)
        for (id, control) in zip(ids.dropFirst(3), otherKeys + [nativeGlobe]) {
            let hit = try XCTUnwrap(view.hitTest(control.center, with: nil))
            XCTAssertTrue(hit === overlay || hit.isDescendant(of: overlay))
            view.beginTouch(id: id, at: control.center)
            XCTAssertFalse(control.accessibilityActivate())
        }
        nativeGlobe.sendActions(for: .touchUpInside)
        XCTAssertEqual(globeProbe.sent, 0)
        view.moveTouches([(ids[0], CGPoint(x: space.x + 20, y: space.y))])
        view.endTouches([(ids[0], space), (ids[2], candidate.center)])
        XCTAssertFalse(overlay.isHidden)
        XCTAssertTrue(emitted.isEmpty)

        let close = try XCTUnwrap(try visibleSubview("keyboard.candidate.close", in: view) as? UIButton)
        close.sendActions(for: .touchUpInside)
        XCTAssertTrue(overlay.isHidden)
        view.endTouches([(ids[1], otherKeys[0].center)])
        for (id, control) in zip(ids.dropFirst(3), otherKeys + [nativeGlobe]) {
            view.endTouches([(id, control.center)])
        }
        XCTAssertTrue(emitted.isEmpty)
        XCTAssertTrue(view.hitTest(nativeGlobe.center, with: nil) === nativeGlobe)
        nativeGlobe.sendActions(for: .touchUpInside)
        XCTAssertEqual(globeProbe.sent, 1)

        let letter = otherKeys[2].center
        view.beginTouch(id: ids[3], at: letter)
        view.endTouches([(ids[3], letter)])
        XCTAssertEqual(emitted, [.text("ك")])
        withExtendedLifetime(contacts) {}
    }

    @MainActor
    func testVoiceOverReviewScrollsMaximumSelectionAtLargestTextSizeAndDismisses() async throws {
        let view = KeyboardSurfaceView()
        view.frame.size = CGSize(width: 320, height: 247)
        view.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        let text = String(repeating: "كَتَبَ\n", count: 73) + "م"
        XCTAssertEqual(text.utf16.count, 512)
        let candidate = KeyboardSurfaceCandidate(mode: .full, text: text)
        let traits = KeyboardSurfaceTraits()
        view.update(snapshot: .init(revision: 7, candidates: [candidate]), traits: traits)
        view.layoutIfNeeded()
        let key = try button("keyboard.candidate.full", in: view)
        let action = try XCTUnwrap(key.accessibilityCustomActions?.last)
        let open = try XCTUnwrap(action.actionHandler)
        XCTAssertTrue(open(action))

        let overlay = try visibleSubview("keyboard.candidate.review", in: view)
        let body = try XCTUnwrap(try visibleSubview("keyboard.candidate.preview", in: view) as? UITextView)
        XCTAssertTrue(overlay.accessibilityViewIsModal)
        XCTAssertTrue(body.isAccessibilityElement)
        XCTAssertEqual(body.text, text)
        XCTAssertGreaterThan(body.font?.pointSize ?? 0, 32)
        XCTAssertGreaterThan(body.contentSize.height, body.bounds.height)
        let scroll = try XCTUnwrap(body.accessibilityCustomActions?.first)
        let scrollForward = try XCTUnwrap(scroll.actionHandler)
        XCTAssertTrue(scrollForward(scroll))
        XCTAssertGreaterThan(body.contentOffset.y, 0)
        let end = body.contentSize.height - body.bounds.height
        body.setContentOffset(CGPoint(x: 0, y: end), animated: false)
        XCTAssertEqual(body.contentOffset.y, end, accuracy: 1)
        XCTAssertTrue(view.accessibilityPerformEscape())
        XCTAssertTrue(overlay.isHidden)

        XCTAssertTrue(open(action))
        view.update(snapshot: .init(revision: 8, candidates: [candidate]), traits: traits)
        XCTAssertTrue(overlay.isHidden)
        XCTAssertFalse(open(action))
        view.layoutIfNeeded()
        let current = try XCTUnwrap(try button("keyboard.candidate.full", in: view).accessibilityCustomActions?.last)
        XCTAssertTrue(try XCTUnwrap(current.actionHandler)(current))
        view.cancelInteractions()
        XCTAssertTrue(overlay.isHidden)
    }

    @MainActor
    func testRawFallbackStatusSurvivesFeedbackAndIdenticalEventsCanRepeatAfterTimeout() async throws {
        let view = KeyboardSurfaceView()
        let traits = KeyboardSurfaceTraits()
        var snapshot = KeyboardSurfaceSnapshot(
            mode: .full, revision: 2, hasPendingWord: true,
            candidates: [.init(mode: .literal, text: "كتب")])
        view.update(snapshot: snapshot, traits: traits)
        view.layoutIfNeeded()
        let status = try visibleSubview("keyboard.candidate.rawFallback", in: view)
        let raw = try button("keyboard.candidate.literal", in: view)
        XCTAssertFalse(status.frame.intersects(raw.frame))
        view.reportFeedback(.markUnavailable)
        view.layoutIfNeeded()
        XCTAssertFalse(status.isHidden)
        view.reportFeedback(nil)
        view.layoutIfNeeded()
        XCTAssertFalse(status.isHidden)

        view.semanticContentAttribute = .forceRightToLeft
        view.setNeedsLayout()
        view.layoutIfNeeded()
        XCTAssertGreaterThan(status.frame.minX, raw.frame.maxX)
        snapshot.revision += 1
        snapshot.candidates = [.init(mode: .full, text: "كتب")]
        view.update(snapshot: snapshot, traits: traits)
        view.layoutIfNeeded()
        XCTAssertTrue(status.isHidden)

        view.update(snapshot: .init(), traits: traits)
        view.reportFeedback(.markUnavailable)
        view.layoutIfNeeded()
        let event = try visibleSubview("keyboard.feedback", in: view)
        try await Task.sleep(for: .seconds(3))
        view.layoutIfNeeded()
        XCTAssertTrue(event.isHidden)
        view.reportFeedback(.markUnavailable)
        view.layoutIfNeeded()
        XCTAssertFalse(event.isHidden)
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

    @MainActor
    private func button(_ identifier: String, in view: UIView) throws -> UIButton {
        try XCTUnwrap(try visibleSubview(identifier, in: view) as? UIButton)
    }

    @MainActor
    private func visibleSubview(_ identifier: String, in view: UIView) throws -> UIView {
        func find(in parent: UIView) -> UIView? {
            for child in parent.subviews where !child.isHidden {
                if child.accessibilityIdentifier == identifier { return child }
                if let descendant = find(in: child) { return descendant }
            }
            return nil
        }
        return try XCTUnwrap(find(in: view), "Missing visible view: \(identifier)")
    }
}

@MainActor
private final class GlobeActionProbe: NSObject {
    private(set) var sent = 0

    @objc func didSend() { sent += 1 }
}
