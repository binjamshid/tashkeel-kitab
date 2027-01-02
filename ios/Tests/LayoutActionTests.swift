import UIKit
import XCTest

final class LayoutActionTests: XCTestCase {
    private let keys = KeyboardSurfaceKeys(strings: .init())

    func testArabicDeleteUsesTheRightFacingSymbolAndStillDeletesBackward() throws {
        for layer in [KeyboardSurfaceLayer.letters, .numbers, .symbols, .emoji(0)] {
            let key = try XCTUnwrap(allKeys(layer: layer).first { $0.id == "key.delete" })
            XCTAssertEqual(key.symbol, "delete.right")
            XCTAssertEqual(key.command, .action(.delete))
        }
    }

    @MainActor
    func testSteppedReturnUsesOneAccessiblePathAndResetsWhenFloating() throws {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow))
        let control = KeyboardSurfaceButton()
        window.addSubview(control)
        defer { control.removeFromSuperview() }
        let key = keys.returnKey(traits: .init(), snapshot: .init())
        let target = CGRect(x: 164, y: 152, width: 70, height: 136)
        let cutout = CGRect(x: 164, y: 220, width: 17.5, height: 68)
        let upper = CGPoint(x: 9, y: 34)
        let lower = CGPoint(x: 9, y: 102)
        let stem = CGPoint(x: 44, y: 102)
        control.configure(key, target: target, capFrame: target.insetBy(dx: 3.5, dy: 3.5),
                          wide: true, returnCutout: cutout)
        control.layoutIfNeeded()
        let path = try XCTUnwrap(control.accessibilityPath)
        for (point, expected) in [(upper, true), (lower, false), (stem, true)] {
            XCTAssertEqual(control.point(inside: point, with: nil), expected)
            let rect = CGRect(origin: point, size: CGSize(width: 1, height: 1))
            XCTAssertEqual(path.contains(UIAccessibility.convertToScreenCoordinates(rect, in: control).origin), expected)
        }
        let small = CGRect(x: 170, y: 160, width: 80, height: 50)
        control.configure(key, target: small, capFrame: small.insetBy(dx: 3, dy: 4), wide: false)
        control.layoutIfNeeded()
        XCTAssertNil(control.accessibilityPath)
        XCTAssertTrue(control.point(inside: CGPoint(x: 9, y: 39), with: nil))
        XCTAssertEqual(control.accessibilityIdentifier, "keyboard.key.return")
    }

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
        XCTAssertEqual(marks.command, .action(.mark("\u{064B}")))
        let scalars = marks.alternatives.compactMap { key -> UInt32? in
            if case .action(.mark(let value)) = key.command, value.unicodeScalars.count == 1 {
                // The dotted circle and its vowel are one extended grapheme.
                XCTAssertEqual(Array(key.title.unicodeScalars), ["◌"] + Array(value.unicodeScalars))
                return value.unicodeScalars.first?.value
            }
            return nil
        }
        XCTAssertEqual(Set(scalars), Set(UInt32(0x064B)...UInt32(0x0652)).union([0x0670]))
        XCTAssertTrue(marks.alternatives.contains { $0.command == .action(.text("ـ")) })
    }

    func testEmojiKeyboardAndAlternatePathsStayReachable() throws {
        let first = keys.rows(layer: .letters, traits: .init(), snapshot: .init())
        XCTAssertEqual(first[3][1].command, .layer(.emoji(0)))
        var glyphs = Set<String>()
        for page in 0..<4 {
            let rows = keys.rows(layer: .emoji(page), traits: .init(), snapshot: .init())
            XCTAssertEqual(rows.count, 4)
            XCTAssertEqual(rows[3].first?.command, .layer(.letters))
            XCTAssertTrue(rows[3].contains { $0.command == .layer(.emoji((page + 1) % 4)) })
            XCTAssertTrue(rows[3].contains { $0.command == .layer(.emoji((page + 3) % 4)) })
            XCTAssertEqual(rows[2].last?.command, .action(.delete))
            for key in rows.prefix(3).flatMap({ $0 }) {
                if case .action(.text(let glyph)) = key.command {
                    XCTAssertEqual(glyph.count, 1)
                    XCTAssertTrue(glyph.unicodeScalars.contains { $0.properties.isEmoji })
                    XCTAssertTrue(glyphs.insert(glyph).inserted)
                }
            }
        }
        XCTAssertEqual(glyphs.count, 104)
        let alif = try XCTUnwrap(first[1].first { $0.title == "ا" })
        XCTAssertEqual(alif.alternatives.map(\.title), ["ا", "أ", "إ", "آ"])
        let action = try XCTUnwrap(first[3].last)
        XCTAssertNotNil(UIImage(systemName: try XCTUnwrap(action.symbol)))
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

    @MainActor
    func testBilingualReadingReviewSupportsVoiceOverAndAppliesOnlyTheDisplayedChoice() throws {
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let keyboard = plugins.appendingPathComponent("TashkeelKeyboard.appex")
        for (language, endings, next, apply) in [
            ("ar", "الأواخر", "الصيغة أو القراءة التالية", "تطبيق على النص المحدّد"),
            ("en", "Endings", "Next form or reading", "Apply to the selection")
        ] {
            let localized = try XCTUnwrap(Bundle(url: keyboard.appendingPathComponent(language + ".lproj")))
            let view = KeyboardSurfaceView(strings: .init(bundle: localized))
            view.frame.size = CGSize(width: 320, height: 247)
            view.semanticContentAttribute = language == "ar" ? .forceRightToLeft : .forceLeftToRight
            try host(view)
            defer { view.removeFromSuperview() }
            var emitted: [KeyboardSurfaceAction] = []
            view.onAction = { emitted.append($0) }
            view.update(snapshot: .init(), traits: .init())
            view.layoutIfNeeded()
            let mode = try button("keyboard.mode.endings", in: view)
            XCTAssertEqual(mode.accessibilityLabel, endings)
            XCTAssertFalse(try XCTUnwrap(mode.accessibilityHint).contains("hint."))
            XCTAssertTrue(mode.accessibilityActivate())
            XCTAssertEqual(emitted, [.selectMode(.endings)])
            emitted.removeAll()

            var snapshot = KeyboardSurfaceSnapshot(mode: .endings, revision: 8, candidates: [
                .init(mode: .endings, text: "علمٌ"),
                .init(mode: .full, text: "عِلْمٌ"),
                .init(mode: .literal, text: "علم"),
                .init(mode: .full, text: "عَلَمٌ", variant: .reading(0)),
                .init(mode: .full, text: "عَلِمَ", variant: .reading(1))
            ])
            view.update(snapshot: snapshot, traits: .init())
            view.layoutIfNeeded()
            let original = try button("keyboard.candidate.literal", in: view)
            let reading = try button("keyboard.candidate.alternative.0", in: view)
            let more = try button("keyboard.candidate.more", in: view)
            XCTAssertEqual(reading.center.x < original.center.x, language == "en")
            XCTAssertGreaterThanOrEqual(more.frame.width, 44)
            XCTAssertTrue(more.accessibilityActivate())
            let body = try XCTUnwrap(try visibleSubview("keyboard.candidate.preview", in: view) as? UITextView)
            let advance = try button("keyboard.candidate.next", in: view)
            let confirm = try button("keyboard.candidate.apply", in: view)
            XCTAssertEqual(advance.accessibilityLabel, next)
            XCTAssertEqual(confirm.accessibilityLabel, apply)
            XCTAssertEqual(body.text, "عَلِمَ")
            advance.sendActions(for: .touchUpInside)
            XCTAssertEqual(body.text, "علمٌ")
            for _ in 1...4 { advance.sendActions(for: .touchUpInside) }
            XCTAssertEqual(body.text, "عَلِمَ")
            XCTAssertTrue(emitted.isEmpty)
            confirm.sendActions(for: .touchUpInside)
            XCTAssertEqual(emitted, [.acceptCandidate(mode: .full, revision: 8, variant: .reading(1))])
            view.layoutIfNeeded()
            XCTAssertTrue(more.accessibilityActivate())
            snapshot.revision += 1
            view.update(snapshot: snapshot, traits: .init())
            confirm.sendActions(for: .touchUpInside)
            XCTAssertEqual(emitted.count, 1)
            XCTAssertTrue(body.accessibilityValue?.isEmpty ?? true)
        }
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
    func testCaptureRejectsStalePendingDeleteButAcceptsFreshPrintableInput() async throws {
        for key in ["keyboard.key.delete", "keyboard.key.text.62a"] {
            let host = LayoutDocument(before: "English ")
            let session = KeyboardInputSession(proxy: host, predict: { _ in nil })
            session.perform(.selectMode(.full))
            session.perform(.text("ك"))
            let view = KeyboardSurfaceView(registerTimer: { _ in })
            bind(view, session: session, host: host)
            XCTAssertTrue(session.state.hasPendingWord)
            let contact = NSObject()
            let tap = (ObjectIdentifier(contact), try button(key, in: view).center)
            host.changeSelection("marked")
            view.beginTouch(id: tap.0, at: tap.1)
            view.endTouches([tap])
            XCTAssertEqual(host.writes, key == "keyboard.key.delete" ? [] : [.insert("ت")])
            XCTAssertFalse(session.state.hasPendingWord)
            withExtendedLifetime(contact) {}
        }
    }

    @MainActor
    func testOverlappingTapsSurviveSynchronousDirectionUpdatesInBothReleaseOrders() async throws {
        for reverseLift in [false, true] {
            for (prefix, keys, text, keyboardType, mode) in [
                ("English ", ["643", "62a"], "كت", UIKeyboardType.default, VowelMode.literal),
                ("كتب ", ["661", "662"], "١٢", .numbersAndPunctuation, .literal),
                ("English ", ["643", "62a"], "كت", .default, .full),
            ] {
                let host = LayoutDocument(before: prefix)
                let session = KeyboardInputSession(proxy: host, predict: { _ in nil })
                session.perform(.selectMode(mode))
                let view = KeyboardSurfaceView(registerTimer: { _ in })
                bind(view, session: session, host: host, traits: .init(keyboardType: keyboardType))
                let contacts = [NSObject(), NSObject()]
                let taps = try zip(contacts, keys).map { contact, key in
                    (ObjectIdentifier(contact), try button("keyboard.key.text." + key, in: view).center)
                }
                for (id, point) in taps { view.beginTouch(id: id, at: point) }
                for tap in reverseLift ? Array(taps.reversed()) : taps { view.endTouches([tap]) }

                if mode == .literal {
                    XCTAssertEqual(host.before, prefix + text)
                    XCTAssertEqual(host.writes, text.map { .insert(String($0)) })
                } else {
                    XCTAssertEqual(session.state.pendingRawText, text)
                    XCTAssertTrue(host.writes.isEmpty)
                }
                withExtendedLifetime(contacts) {}
            }
        }
    }

    @MainActor
    func testScrubKeepsItsDirectionWhenEachStepRendersNewHostDirection() async throws {
        let host = LayoutDocument(before: "English ك")
        let session = KeyboardInputSession(proxy: host, predict: { _ in nil })
        var timers: [Timer] = []
        let view = KeyboardSurfaceView(registerTimer: { timers.append($0) })
        bind(view, session: session, host: host)
        let contact = NSObject()
        let id = ObjectIdentifier(contact)
        let space = try button("keyboard.key.space", in: view).center
        view.beginTouch(id: id, at: space)
        try XCTUnwrap(timers.first).fire()
        for distance in [CGFloat(10), CGFloat(20)] {
            view.moveTouches([(id, CGPoint(x: space.x + distance, y: space.y))])
        }
        view.endTouches([(id, space)])
        XCTAssertEqual(host.writes, [.move(-1), .move(-1)])
        XCTAssertEqual(host.before, "English")
        XCTAssertEqual(host.after, " ك")
        withExtendedLifetime(contact) {}
    }

    @MainActor
    func testScrubDeliversCapturedRevisionToSessionAfterPredictionRefreshAndAfterAnEarlierEdit() async throws {
        for changedWord in [false, true] {
            let host = LayoutDocument(before: "ب ")
            var ready = false
            let session = KeyboardInputSession(proxy: host, predictionAvailable: { ready }, predict: { source in
                let full = source.replacingOccurrences(of: "ك", with: "كَ").replacingOccurrences(of: "ت", with: "تَ")
                return VocalizedForms(raw: source, full: full, internalOnly: source)
            })
            session.perform(.selectMode(.full))
            let pending = session.perform(.text("ك"))
            var timers: [Timer] = []
            let view = KeyboardSurfaceView(registerTimer: { timers.append($0) })
            let render = bind(view, session: session, host: host)
            let contacts = [NSObject(), NSObject()]
            let (letterID, spaceID) = (ObjectIdentifier(contacts[0]), ObjectIdentifier(contacts[1]))
            let letter = try button("keyboard.key.text.62a", in: view).center
            let space = try button("keyboard.key.space", in: view).center
            if changedWord { view.beginTouch(id: letterID, at: letter) }
            view.beginTouch(id: spaceID, at: space)
            try XCTUnwrap(timers.last).fire()
            ready = true
            let refreshed = session.refreshPrediction()
            XCTAssertNotEqual(refreshed.revision, pending.revision)
            XCTAssertNotEqual(refreshed.pendingText, pending.pendingText)
            render(refreshed)
            if changedWord { view.endTouches([(letterID, letter)]) }
            view.moveTouches([(spaceID, CGPoint(x: space.x + 10, y: space.y))])
            view.endTouches([(spaceID, space)])
            if changedWord {
                XCTAssertTrue(host.writes.isEmpty)
                XCTAssertEqual(session.state.pendingRawText, "كت")
                XCTAssertEqual(session.state.feedback, .finishPendingWord)
            } else {
                XCTAssertEqual(host.writes, [.insert("ك"), .move(-1)])
            }
            withExtendedLifetime(contacts) {}
        }
    }

    @MainActor
    func testAlternatePopupCancelsPreexistingHoldsQueuedActionsAndCoveredSlides() async throws {
        let host = LayoutDocument(selectedText: "هذا نص عربي")
        let session = KeyboardInputSession(proxy: host, predict: { _ in nil })
        var timers: [Timer] = []
        let view = KeyboardSurfaceView(registerTimer: { timers.append($0) })
        bind(view, session: session, host: host)
        let contacts = (0..<5).map { _ in NSObject() }
        let ids = contacts.map(ObjectIdentifier.init)
        let space = try button("keyboard.key.space", in: view).center
        let delete = try button("keyboard.key.delete", in: view)
        let returnKey = try button("keyboard.key.return", in: view).center
        let punctuation = try button("keyboard.key.marks", in: view).center
        let coveredDelete = CGPoint(x: 350, y: 170)
        XCTAssertTrue(delete.frame.contains(coveredDelete))

        view.beginTouch(id: ids[0], at: space)
        view.beginTouch(id: ids[1], at: delete.center)
        try XCTUnwrap(timers.first).fire()
        XCTAssertEqual(timers.count, 2)
        try XCTUnwrap(timers.dropFirst().first).fire()
        XCTAssertEqual(timers.count, 3)
        let deleteRepeat = try XCTUnwrap(timers.last)
        view.beginTouch(id: ids[2], at: returnKey)
        view.endTouches([(ids[2], returnKey)])
        view.beginTouch(id: ids[3], at: punctuation)
        try XCTUnwrap(timers.last).fire()

        let popup = try visibleSubview("keyboard.alternates", in: view)
        XCTAssertTrue(popup.frame.contains(coveredDelete))
        XCTAssertFalse(deleteRepeat.isValid)
        XCTAssertFalse(delete.accessibilityActivate())
        view.moveTouches([(ids[0], CGPoint(x: space.x + 20, y: space.y))])
        view.beginTouch(id: ids[4], at: space)
        view.moveTouches([(ids[4], coveredDelete)])
        view.endTouches([(ids[4], coveredDelete)])
        let outside = CGPoint(x: -10, y: -10)
        view.moveTouches([(ids[3], outside)])
        view.endTouches([(ids[3], outside), (ids[0], space), (ids[1], delete.center)])
        XCTAssertTrue(popup.isHidden)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(host.selectedText, "هذا نص عربي")

        let letter = try button("keyboard.key.text.643", in: view).center
        view.beginTouch(id: ids[4], at: letter)
        view.endTouches([(ids[4], letter)])
        XCTAssertEqual(host.writes, [.insert("ك")])
        withExtendedLifetime(contacts) {}
    }

    @MainActor
    func testAlternateAndModePopupsBlockGlobeAndKeepTheirOwnActivationPaths() async throws {
        var timers: [Timer] = []
        let view = KeyboardSurfaceView(registerTimer: { timers.append($0) })
        try host(view)
        defer { view.removeFromSuperview() }
        var emitted: [KeyboardSurfaceAction] = []
        view.onAction = { emitted.append($0) }
        view.captureAction = { { emitted.append($0) } }
        view.update(snapshot: .init(), traits: .init(needsInputModeSwitchKey: true))
        view.layoutIfNeeded()
        let globe = view.systemGlobeButton
        let globeProbe = GlobeActionProbe()
        globe.addTarget(globeProbe, action: #selector(GlobeActionProbe.didSend), for: .touchUpInside)
        let contacts = [NSObject(), NSObject()]
        let (owner, competitor) = (ObjectIdentifier(contacts[0]), ObjectIdentifier(contacts[1]))
        let alif = try button("keyboard.key.text.627", in: view).center
        view.beginTouch(id: owner, at: alif)
        try XCTUnwrap(timers.last).fire()
        let popup = try visibleSubview("keyboard.alternates", in: view)
        let hamza = try button("keyboard.alternate.key.text.623", in: view)
        let choice = popup.convert(hamza.center, to: view)
        XCTAssertFalse(view.hitTest(globe.center, with: nil) === globe)
        XCTAssertFalse(globe.accessibilityActivate())
        globe.sendActions(for: .touchUpInside)
        view.beginTouch(id: competitor, at: choice)
        view.endTouches([(competitor, choice), (owner, choice)])
        XCTAssertEqual(emitted, [.text("أ")])
        XCTAssertEqual(globeProbe.sent, 0)

        view.layoutIfNeeded()
        view.update(snapshot: .init(revision: 2, candidates: [.init(mode: .full, text: "كَتَبَ")]),
                    traits: .init(needsInputModeSwitchKey: true))
        view.layoutIfNeeded()
        let menu = try button("keyboard.mode.menu", in: view).center
        view.beginTouch(id: owner, at: menu)
        view.endTouches([(owner, menu)])
        XCTAssertFalse(view.hitTest(globe.center, with: nil) === globe)
        globe.sendActions(for: .touchUpInside)
        let full = try button("keyboard.mode.popup.full", in: view)
        let menuChoice = popup.convert(full.center, to: view)
        view.beginTouch(id: owner, at: menuChoice)
        view.beginTouch(id: competitor, at: globe.center)
        view.endTouches([(competitor, globe.center), (owner, menuChoice)])
        XCTAssertEqual(emitted, [.text("أ"), .selectMode(.full)])
        XCTAssertTrue(view.hitTest(globe.center, with: nil) === globe)
        globe.sendActions(for: .touchUpInside)
        XCTAssertEqual(globeProbe.sent, 1)

        view.beginTouch(id: owner, at: menu)
        view.endTouches([(owner, menu)])
        XCTAssertFalse(popup.frame.contains(globe.center))
        view.beginTouches([(owner, globe.center), (competitor, alif)])
        view.endTouches([(owner, globe.center), (competitor, alif)])
        XCTAssertTrue(popup.isHidden)
        XCTAssertEqual(emitted, [.text("أ"), .selectMode(.full)])
        withExtendedLifetime(contacts) {}
    }

    @MainActor
    func testRestrictedFieldFeedbackUsesItsOwnMessage() async throws {
        let strings = KeyboardSurfaceStrings()
        let view = KeyboardSurfaceView(strings: strings, registerTimer: { _ in })
        view.reportFeedback(.fieldRestricted)
        view.layoutIfNeeded()
        let event = try XCTUnwrap(try visibleSubview("keyboard.feedback", in: view) as? UILabel)
        XCTAssertEqual(event.text, strings["feedback.fieldRestricted"])
        XCTAssertNotEqual(event.text, strings["feedback.contextUnavailable"])
    }

    @MainActor
    func testHeldReviewDiscardsQueuedTapsAndShieldsKeysAndGlobeUntilClosed() async throws {
        let view = KeyboardSurfaceView()
        try host(view)
        defer { view.removeFromSuperview() }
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
        try host(view)
        defer { view.removeFromSuperview() }
        view.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        view.updateTraitsIfNeeded()
        XCTAssertEqual(view.traitCollection.preferredContentSizeCategory, .accessibilityExtraExtraExtraLarge)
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

    // Target-action delivery and inherited Dynamic Type require a real UIKit environment.
    @MainActor
    private func host(_ view: KeyboardSurfaceView) throws {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        let window = try XCTUnwrap(windows.first(where: \.isKeyWindow))
        view.frame.origin = CGPoint(x: 0, y: 100)
        window.addSubview(view)
        window.layoutIfNeeded()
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

    @discardableResult
    @MainActor
    private func bind(
        _ view: KeyboardSurfaceView, session: KeyboardInputSession, host: LayoutDocument,
        traits: KeyboardSurfaceTraits = .init()
    ) -> (KeyboardInputState) -> Void {
        var displayedGeneration: UInt64?
        let render: (KeyboardInputState) -> Void = { [weak view] state in
            guard let view else { return }
            if displayedGeneration != state.generation {
                displayedGeneration = state.generation
                view.cancelInteractions()
            }
            var traits = traits
            let rtl = state.hasPendingWord || CursorDirection.isRTL(before: host.before, after: host.after)
            traits.cursorDirection = rtl ? .rightToLeft : .leftToRight
            view.update(snapshot: .init(
                mode: state.mode, revision: state.revision, hasPendingWord: state.hasPendingWord,
                candidates: state.candidates
            ), traits: traits)
            view.layoutIfNeeded()
        }
        view.captureAction = {
            let token = session.beginInput()
            if displayedGeneration != session.state.generation { render(session.state) }
            return { action in
                let input: KeyboardInputAction
                switch action {
                case .text(let text): input = .text(text)
                case .delete: input = .backspace
                case .space: input = .space
                case .returnKey: input = .returnKey
                case let .moveCursor(offset, revision): input = .scrub(offset: offset, finishingPendingRevision: revision)
                default:
                    XCTFail("Unexpected surface action: \(action)")
                    return
                }
                render(session.perform(input, token: token))
            }
        }
        render(session.refresh())
        return render
    }
}

@MainActor
private final class LayoutDocument: KeyboardDocumentProxy {
    enum Write: Equatable { case insert(String), delete, move(Int) }
    private let id = UUID()
    private(set) var before: String
    private(set) var after = ""
    private(set) var selectedText: String?
    private(set) var writes: [Write] = []

    init(before: String = "", selectedText: String? = nil) {
        self.before = before
        self.selectedText = selectedText
    }

    func read() -> KeyboardDocumentSnapshot {
        .init(documentID: id, hasText: !before.isEmpty || !after.isEmpty || selectedText != nil,
              before: before, after: after, selectedText: selectedText)
    }

    func changeSelection(_ value: String) { selectedText = value }

    func insertText(_ text: String) {
        writes.append(.insert(text))
        before += text
        selectedText = nil
    }

    func deleteBackward() {
        writes.append(.delete)
        if selectedText == nil, !before.isEmpty { before.removeLast() }
        selectedText = nil
    }

    func adjustTextPosition(byCharacterOffset offset: Int) {
        writes.append(.move(offset))
        if offset < 0 {
            let count = min(-offset, before.count)
            after = String(before.suffix(count)) + after
            before.removeLast(count)
        } else {
            let count = min(offset, after.count)
            before += String(after.prefix(count))
            after.removeFirst(count)
        }
    }
}

@MainActor
private final class GlobeActionProbe: NSObject {
    private(set) var sent = 0

    @objc func didSend() { sent += 1 }
}
