import Foundation
import XCTest

final class InputSessionTests: XCTestCase {
    @MainActor
    func testDirectStartsLiteralAndPreservesOverlappingTouchDownOrder() async {
        let host = InputFakeDocument(behavior: .immediateCommit)
        let session = makeSession(host)
        XCTAssertEqual(session.refresh().mode, .literal)
        let first = session.beginInput()
        let second = session.beginInput()

        session.perform(.text("ب"), token: nil)
        session.perform(.text("ك"), token: first)
        session.perform(.text("ت"), token: second)
        XCTAssertEqual(host.writes, [.insertion("ك"), .insertion("ت")])
        XCTAssertEqual(host.before, "كت")
        XCTAssertFalse(session.state.hasPendingWord)

        host.selectedText = "ب"
        host.after = "ج"
        host.before = "ا"
        session.externalChange()
        session.perform(.text("ت"))
        session.perform(.backspace)
        XCTAssertEqual(Array(host.writes.suffix(2)), [.insertion("ت"), .delete])
        XCTAssertEqual(host.before, "ا")
        XCTAssertEqual(host.after, "ج")
    }

    @MainActor
    func testSpacePunctuationDigitAndSymbolEachCommitOneVisibleRevision() async {
        for (action, delimiter) in [
            (KeyboardInputAction.space, " "),
            (.text("،"), "،"),
            (.text("١"), "١"),
            (.text("@"), "@")
        ] {
            let host = InputFakeDocument(behavior: .immediateCommit)
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            session.perform(.text("ك"))
            session.perform(.text("ت"))
            XCTAssertEqual(session.state.pendingText, "كَتَ")
            XCTAssertTrue(host.writes.isEmpty)

            session.perform(action)
            XCTAssertEqual(host.writes, [.insertion("كَتَ" + delimiter)])
            XCTAssertEqual(host.before, "كَتَ" + delimiter)
            XCTAssertFalse(session.state.hasPendingWord)
        }
    }

    @MainActor
    func testReturnConfirmsThenRequiresTouchDownAfterConfirmation() async {
        let host = InputFakeDocument()
        host.traits.enablesReturnKeyAutomatically = true
        let session = makeSession(host)
        XCTAssertFalse(session.refresh().isReturnEnabled)
        session.perform(.returnKey)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        XCTAssertTrue(session.state.isReturnEnabled)
        let confirmation = session.beginInput()
        let alreadyHeld = session.beginInput()

        session.perform(.returnKey, token: confirmation)
        session.perform(.returnKey, token: confirmation)
        session.perform(.returnKey, token: alreadyHeld)
        XCTAssertFalse(session.state.hasPendingWord)
        XCTAssertEqual(host.writes, [.insertion("كَ")])

        session.perform(.returnKey, token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("كَ"), .insertion("\n")])
    }

    @MainActor
    func testReturnWithDelayedEchoStillConfirmsExactlyOnce() async {
        let host = InputFakeDocument(behavior: .delayed)
        host.traits.enablesReturnKeyAutomatically = true
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        let confirmation = session.beginInput()
        let generation = session.state.generation

        session.perform(.returnKey, token: confirmation)
        XCTAssertFalse(session.state.hasPendingWord)
        XCTAssertFalse(session.state.isReturnEnabled)
        session.perform(.returnKey, token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("كَ")])

        host.deliverDelayedWrites()
        XCTAssertTrue(session.refresh().isReturnEnabled)
        XCTAssertEqual(session.state.generation, generation)
        session.perform(.returnKey, token: confirmation)
        session.perform(.returnKey, token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("كَ"), .insertion("\n")])
    }

    @MainActor
    func testStaleRevisionRejectsCandidateAndOneOffLiteralKeepsFullMode() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        let old = session.perform(.text("ك"))
        let touch = session.beginInput()
        let current = session.perform(.text("ت"))
        XCTAssertNotEqual(old.revision, current.revision)
        XCTAssertEqual(old.generation, current.generation)
        XCTAssertEqual(current.candidates.map(\.text), ["كَتَ", "كت"])

        session.perform(.chooseCandidate(mode: .full, revision: old.revision), token: touch)
        XCTAssertTrue(host.writes.isEmpty)
        session.perform(.chooseCandidate(mode: .literal, revision: current.revision), token: touch)
        XCTAssertEqual(host.writes, [.insertion("كت")])
        XCTAssertEqual(session.state.mode, .full)

        session.perform(.space)
        session.perform(.text("ب"))
        session.perform(.space)
        XCTAssertEqual(host.writes, [.insertion("كت"), .insertion(" "), .insertion("بَ ")])
    }

    @MainActor
    func testSwitchingModesPreservesRawEditsAndDirectCommitsRawOnce() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        session.perform(.mark("\u{0651}"))
        session.perform(.mark("\u{064e}"))
        session.perform(.text("ت"))
        let raw = "ك\u{0651}\u{064e}ت"
        assertBytes(session.state.pendingRawText, raw)
        assertBytes(session.state.pendingText, raw + "\u{064e}")

        session.perform(.selectMode(.internalOnly))
        assertBytes(session.state.pendingRawText, raw)
        assertBytes(session.state.pendingText, raw)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.selectMode(.literal))
        XCTAssertEqual(host.writes, [.insertion(raw)])
        XCTAssertFalse(session.state.hasPendingWord)
        XCTAssertEqual(session.state.mode, .literal)
    }

    @MainActor
    func testInternalPreviewIsIndependentAndAlternateLeavesModeSelected() async {
        let host = InputFakeDocument()
        let session = makeSession(host) { raw in
            if raw == "كتب" {
                return VocalizedForms(raw: raw, full: "كَتَبَ", internalOnly: "كَتَب")
            }
            return syntheticPrediction(raw)
        }
        session.perform(.selectMode(.internalOnly))
        for letter in ["ك", "ت", "ب"] { session.perform(.text(letter)) }
        let preview = session.state
        XCTAssertEqual(preview.pendingText, "كَتَب")
        XCTAssertEqual(preview.candidates.map(\.mode), [.internalOnly, .full, .literal])

        session.perform(.chooseCandidate(mode: .full, revision: preview.revision))
        XCTAssertEqual(host.writes, [.insertion("كَتَبَ")])
        XCTAssertEqual(session.state.mode, .internalOnly)
    }

    @MainActor
    func testManualToggleMakesInferredMarkExplicitThenKeepsBaseBareAcrossEdits() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        assertBytes(session.state.pendingRawText, "ك")
        assertBytes(session.state.pendingText, "كَ")

        session.perform(.mark("\u{064e}"))
        assertBytes(session.state.pendingRawText, "كَ")
        session.perform(.mark("\u{064e}"))
        assertBytes(session.state.pendingText, "ك")
        session.perform(.text("ت"))
        assertBytes(session.state.pendingText, "كتَ")

        session.perform(.selectMode(.internalOnly))
        assertBytes(session.state.pendingText, "كت")
        XCTAssertEqual(session.state.candidates.map(\.text), ["كت", "كتَ"])
        session.perform(.backspace)
        assertBytes(session.state.pendingText, "ك")
        session.perform(.backspace)
        assertBytes(session.state.pendingRawText, "كَ")
        session.perform(.backspace)
        assertBytes(session.state.pendingRawText, "ك")
        session.perform(.selectMode(.full))
        assertBytes(session.state.pendingText, "كَ")
        session.perform(.backspace)
        XCTAssertFalse(session.state.hasPendingWord)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.backspace)
        XCTAssertEqual(host.writes, [.delete])
    }

    @MainActor
    func testMarkCompatibilityReplacementAndUndoPreserveScalarOrder() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ل"))
        session.perform(.mark("\u{0650}")) // kasra
        session.perform(.mark("\u{0651}")) // shadda
        session.perform(.mark("\u{0670}")) // dagger alif displaces kasra
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{0670}")
        session.perform(.mark("\u{064e}"))
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{0670}\u{064e}")

        XCTAssertEqual(session.perform(.mark("\u{0653}")).feedback, .invalidMark)
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{0670}\u{064e}")
        session.perform(.mark("\u{064c}")) // tanwin displaces fatha and dagger alif
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{064c}")
        session.perform(.mark("\u{0652}")) // sukun displaces shadda and tanwin
        assertBytes(session.state.pendingRawText, "ل\u{0652}")
        session.perform(.mark("\u{0651}")) // shadda displaces sukun
        assertBytes(session.state.pendingRawText, "ل\u{0651}")
        session.perform(.backspace)
        assertBytes(session.state.pendingRawText, "ل\u{0652}")
        session.perform(.backspace)
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{064c}")
        session.perform(.backspace)
        assertBytes(session.state.pendingRawText, "ل\u{0651}\u{0670}\u{064e}")

        session.perform(.finishComposition)
        XCTAssertEqual(host.writes, [.insertion("ل\u{0651}\u{0670}\u{064e}")])
    }

    @MainActor
    func testFortyNinthBaseFlushesRawAndStaysLiteralUntilBoundary() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        for _ in 0..<48 { session.perform(.text("ك")) }
        XCTAssertEqual(session.state.pendingRawText?.utf16.count, 48)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.text("ت"))
        session.perform(.text("ب"))
        session.perform(.space)
        XCTAssertEqual(host.writes, [
            .insertion(String(repeating: "ك", count: 48) + "ت"),
            .insertion("ب"),
            .insertion(" ")
        ])

        session.perform(.text("ك"))
        XCTAssertEqual(session.state.pendingText, "كَ")
    }

    @MainActor
    func testManualEditCrossingUTF16CapFlushesRawIncludingTheMark() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        for _ in 0..<35 {
            session.perform(.text("ل"))
            session.perform(.mark("\u{0651}"))
            session.perform(.mark("\u{064e}"))
            session.perform(.mark("\u{0670}"))
        }
        session.perform(.text("ك"))
        session.perform(.text("ل"))
        session.perform(.mark("\u{0651}"))
        session.perform(.mark("\u{064e}"))
        XCTAssertEqual(session.state.pendingRawText?.utf16.count, 144)

        session.perform(.mark("\u{0670}"))
        let expected = String(repeating: "ل\u{0651}\u{064e}\u{0670}", count: 35)
            + "كل\u{0651}\u{064e}\u{0670}"
        XCTAssertEqual(host.writes, [.insertion(expected)])
        XCTAssertFalse(session.state.hasPendingWord)
    }

    @MainActor
    func testTatweelAndJoinControlsFlushRawWithoutInferringPartialWords() async {
        for continuation in ["ـ", "\u{200d}", "\u{200c}"] {
            let host = InputFakeDocument()
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            session.perform(.text("ك"))
            session.perform(.text(continuation))
            session.perform(.text("ت"))
            session.perform(.space)
            XCTAssertEqual(host.writes, [.insertion("ك" + continuation), .insertion("ت"), .insertion(" ")])

            session.perform(.text("ب"))
            XCTAssertEqual(session.state.pendingText, "بَ")
        }
    }

    @MainActor
    func testDirectMarksAppendOnlyWhenSafe() async {
        let host = InputFakeDocument(before: "ب")
        let session = makeSession(host)
        session.perform(.mark("\u{064e}"))
        session.perform(.mark("\u{0651}"))
        assertBytes(host.before, "ب\u{064e}\u{0651}")
        XCTAssertEqual(session.perform(.mark("\u{0651}")).feedback, .markUnavailable)
        XCTAssertEqual(session.perform(.mark("\u{0650}")).feedback, .markUnavailable)
        XCTAssertEqual(host.writes, [.insertion("\u{064e}"), .insertion("\u{0651}")])

        for (left, right, selected) in [
            ("ك", "ت", nil), ("ك", "\u{064e}", nil), ("ك", "\u{200d}", nil),
            ("كـ", "", nil), ("ا\u{0654}", "", nil), ("ك", "", "ت"),
            ("ب\u{064e}\u{0650}", "", nil)
        ] as [(String, String, String?)] {
            let splitHost = InputFakeDocument(before: left, after: right, selectedText: selected)
            let splitSession = makeSession(splitHost)
            XCTAssertEqual(splitSession.perform(.mark("\u{0651}")).feedback, .markUnavailable)
            XCTAssertTrue(splitHost.writes.isEmpty)
        }
    }

    @MainActor
    func testWordStartRequiresObservableCompatibleBoundariesAndTraits() async {
        struct Context {
            let before: String?
            let after: String?
            let hasText: Bool
            let pending: Bool
        }
        let contexts = [
            Context(before: nil, after: nil, hasText: false, pending: true),
            Context(before: "x", after: nil, hasText: false, pending: false),
            Context(before: nil, after: nil, hasText: true, pending: false),
            Context(before: nil, after: " ب", hasText: true, pending: false),
            Context(before: "", after: " ب", hasText: true, pending: true),
            Context(before: " ", after: nil, hasText: true, pending: true),
            Context(before: "ك ", after: "،ب", hasText: true, pending: true),
            Context(before: "ك ", after: "ب", hasText: true, pending: false),
            Context(before: "ك ", after: "\u{064e}", hasText: true, pending: false),
            Context(before: "ك", after: nil, hasText: true, pending: false)
        ]
        for context in contexts {
            let host = InputFakeDocument(before: context.before, after: context.after)
            host.hasTextOverride = context.hasText
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            let state = session.perform(.text("ت"))
            XCTAssertEqual(state.hasPendingWord, context.pending)
            XCTAssertEqual(host.writes, context.pending ? [] : [.insertion("ت")])
            XCTAssertEqual(state.mode, .full)
        }

        for traits in [
            KeyboardInputTraits(autocorrectionDisabled: true),
            KeyboardInputTraits(restrictedKeyboard: true)
        ] {
            let host = InputFakeDocument()
            host.traits = traits
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            XCTAssertEqual(session.perform(.text("ت")).feedback, .contextUnavailable)
            XCTAssertEqual(host.writes, [.insertion("ت")])
        }
        let missingID = InputFakeDocument()
        missingID.documentID = nil
        let session = makeSession(missingID)
        session.perform(.selectMode(.full))
        XCTAssertFalse(session.perform(.text("ت")).hasPendingWord)
        XCTAssertEqual(missingID.writes, [.insertion("ت")])
    }

    @MainActor
    func testContextUsesAtMostTwoCompleteWordsAndStripsOnlyTemporaryMarks() async {
        let contexts = [
            ("قبل  السلام عليكم  ", "السلام عليكم ل"),
            ("قبل  السَّلَامُ عَلَيْكُمْ  ", "السلام عليكم ل"),
            (String(repeating: "س", count: 120) + " السَّلَامُ ", "السلام ل"),
            ("السَّلَامُ، ", "ل"),
            ("السَّلَامُ\n ", "ل"),
            ("السَّلَامُ\u{200c} ", "ل")
        ]
        for (before, request) in contexts {
            let host = InputFakeDocument(before: before)
            var requests: [String] = []
            let session = makeSession(host) { raw in
                requests.append(raw)
                return syntheticPrediction(raw)
            }
            session.perform(.selectMode(.full))
            session.perform(.text("ل"))
            XCTAssertEqual(requests, [request])
            XCTAssertEqual(session.state.pendingText, "لَ")
            session.perform(.space)
            XCTAssertEqual(host.writes, [.insertion("لَ ")])
            assertBytes(host.before, before + "لَ ")
        }
    }

    @MainActor
    func testTwoRapidWordsKeepTheirOwnChoicesAndContext() async {
        let host = InputFakeDocument(behavior: .immediateCommit)
        var requests: [String] = []
        let session = makeSession(host) { raw in
            requests.append(raw)
            return syntheticPrediction(raw)
        }
        session.perform(.selectMode(.full))
        let token = session.beginInput()
        session.perform(.text("ل"), token: token)
        session.perform(.text("ل"), token: token)
        session.perform(.text("ه"), token: token)
        session.perform(.space, token: token)
        session.perform(.text("ل"), token: token)
        session.perform(.text("ل"), token: token)
        session.perform(.text("ه"), token: token)
        session.perform(.mark("\u{0650}"), token: token)
        session.perform(.space, token: token)

        XCTAssertTrue(requests.contains("لله"))
        XCTAssertTrue(requests.contains("لله للهِ"))
        XCTAssertEqual(host.writes, [.insertion("لَلَهَ "), .insertion("لَلَهِ ")])
    }

    @MainActor
    func testSelectablePassageIsExplicitAndOneInsertWithExactRawBytes() async {
        let host = InputFakeDocument(before: "ب ", after: "،ت", selectedText: "ك تَ")
        let session = makeSession(host)
        let state = session.refresh()
        XCTAssertTrue(state.hasSelection)
        XCTAssertFalse(state.hasPendingWord)
        XCTAssertEqual(state.candidates.map(\.text), ["كَ تَ", "ك تَ"])
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.chooseCandidate(mode: .full, revision: state.revision))
        session.perform(.chooseCandidate(mode: .full, revision: state.revision))
        XCTAssertEqual(host.writes, [.insertion("كَ تَ")])
        assertBytes(host.before, "ب كَ تَ")
        assertBytes(host.after, "،ت")
        XCTAssertFalse(session.state.hasSelection)
    }

    @MainActor
    func testSelectionRejectsPartialGraphemesUnknownEdgesAndOversize() async {
        let contexts: [(String?, String?, String)] = [
            ("ب", "", "ت"),
            ("", "\u{064e}", "ت"),
            ("", "\u{200d}", "ت"),
            ("\u{200c}", "", " ت"),
            ("", "ب", "ت"),
            (nil, "", "ت"),
            ("", nil, "ت"),
            ("", "", "\u{064e}ت"),
            ("", "", "ت\u{200d}ب"),
            ("", "", "ا\u{0654}")
        ]
        for (left, right, selected) in contexts {
            let host = InputFakeDocument(before: left, after: right, selectedText: selected)
            let session = makeSession(host)
            let state = session.refresh()
            XCTAssertEqual(state.feedback, .contextUnavailable)
            XCTAssertTrue(state.candidates.isEmpty)
            session.perform(.chooseCandidate(mode: .full, revision: state.revision))
            XCTAssertTrue(host.writes.isEmpty)
        }
        let maxSelection = InputFakeDocument(selectedText: String(repeating: "ت", count: 512))
        XCTAssertFalse(makeSession(maxSelection).refresh().candidates.isEmpty)

        let tooLong = InputFakeDocument(selectedText: String(repeating: "ت", count: 513))
        let session = makeSession(tooLong)
        XCTAssertEqual(session.refresh().feedback, .selectionTooLong)
        XCTAssertTrue(session.state.candidates.isEmpty)
        session.perform(.selectMode(.full))
        session.perform(.text("ب"))
        XCTAssertEqual(tooLong.writes, [.insertion("ب")])
    }

    @MainActor
    func testSelectionChangedBetweenActionReadAndWriteCannotBeReplaced() async {
        let host = InputFakeDocument(selectedText: "ك")
        let session = makeSession(host)
        let touch = session.beginInput()
        let revision = session.state.revision
        let writeRead = host.readCount + 2
        host.onRead = { [weak host] in
            if let host, host.readCount == writeRead { host.selectedText = "ت" }
        }

        session.perform(.chooseCandidate(mode: .full, revision: revision), token: touch)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(session.state.candidates.first?.text, "تَ")
        XCTAssertNotEqual(session.state.revision, revision)
    }

    @MainActor
    func testIdenticalObservedAnchorsStillInvalidateOnExplicitExternalChange() async {
        let host = InputFakeDocument(before: " ")
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        let pending = session.perform(.text("ك"))
        let held = session.beginInput()
        XCTAssertEqual(session.refresh().revision, pending.revision)

        session.externalChange()
        session.perform(.text("ت"), token: held)
        session.perform(.backspace, token: held)
        session.perform(.chooseCandidate(mode: .full, revision: pending.revision))
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertFalse(session.state.hasPendingWord)

        session.perform(.text("ب"))
        session.perform(.space)
        XCTAssertEqual(host.writes, [.insertion("بَ ")])
    }

    @MainActor
    func testCanonicalButByteDifferentAnchorsCancelPendingAndFreshActionUsesCurrentField() async {
        let first = "ب\u{0651}\u{064e} "
        let second = "ب\u{064e}\u{0651} "
        XCTAssertEqual(first, second)
        let host = InputFakeDocument(before: first)
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        let held = session.beginInput()

        host.before = second
        let state = session.perform(.space, token: held)
        XCTAssertEqual(state.feedback, .compositionCancelled)
        XCTAssertFalse(state.hasPendingWord)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.text("ت"))
        session.perform(.space)
        XCTAssertEqual(host.writes, [.insertion("تَ ")])
        assertBytes(host.before, second + "تَ ")
    }

    @MainActor
    func testFieldSwitchWithIdenticalAnchorsRejectsOldOverlappingTouch() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        let oldA = session.beginInput()
        let oldB = session.beginInput()
        // The surface would keep an early B-up queued behind A. Any work from
        // either touch is stale once the field changes, even with identical text.
        host.documentID = UUID()
        session.perform(.text("ب"), token: oldB)
        session.perform(.text("ا"), token: oldA)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.text("ج"), token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("ج")])
    }

    @MainActor
    func testIgnoringHostDoesNotRetryOrStartCompositionAtStaleAnchor() async {
        let host = InputFakeDocument(behavior: .ignoring)
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        session.perform(.space)
        session.refresh()
        session.refreshPrediction()
        XCTAssertEqual(host.writes, [.insertion("كَ ")])
        XCTAssertFalse(session.state.hasPendingWord)

        let next = session.perform(.text("ت"))
        XCTAssertEqual(next.feedback, .contextUnavailable)
        XCTAssertFalse(next.hasPendingWord)
        XCTAssertEqual(host.writes, [.insertion("كَ "), .insertion("ت")])
    }

    @MainActor
    func testDelayedWordEchoRecoversCompositionAtTheObservedBoundary() async {
        let host = InputFakeDocument(behavior: .delayed)
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        session.perform(.space)
        XCTAssertEqual(host.writes, [.insertion("كَ ")])
        XCTAssertFalse(session.state.hasPendingWord)

        host.deliverDelayedWrites()
        session.refresh()
        XCTAssertEqual(session.perform(.text("ت")).pendingText, "تَ")
        session.perform(.space)
        host.deliverDelayedWrites()
        XCTAssertEqual(host.writes, [.insertion("كَ "), .insertion("تَ ")])
        assertBytes(host.before, "كَ تَ ")
    }

    @MainActor
    func testNormalizingHostProvidesFeedbackWithoutRepeatingTheInsert() async {
        let host = InputFakeDocument(behavior: .normalizing)
        let session = makeSession(host)
        let original = "ا\u{0654}"
        let state = session.perform(.text(original))
        XCTAssertEqual(state.feedback, .documentChanged)
        XCTAssertEqual(host.writes, [.insertion(original)])
        assertBytes(host.before, "أ")
        session.refresh()
        XCTAssertEqual(host.writes.count, 1)
    }

    @MainActor
    func testFocusChangeAndReentrantReturnDuringEveryWriteKindNeverWriteNextField() async {
        for action in [
            KeyboardInputAction.space, .returnKey, .finishComposition, .text("١"), .backspace, .move(1)
        ] {
            let host = InputFakeDocument(before: " ")
            let session = makeSession(host)
            switch action {
            case .backspace, .move:
                break
            default:
                session.perform(.selectMode(.full))
                session.perform(.text("ك"))
            }
            let touch = session.beginInput()
            host.onWrite = { [weak host, weak session] in
                guard let host, let session else { return }
                XCTAssertTrue(session.isPerformingProxyOperation)
                host.documentID = UUID()
                host.before = ""
                host.after = ""
                session.externalChange()
                session.perform(.returnKey)
                session.perform(.text("ت"), token: touch)
            }

            session.perform(action, token: touch)
            session.perform(.returnKey, token: touch)
            XCTAssertEqual(host.writes.count, 1)
            XCTAssertEqual(host.before, "")
            XCTAssertFalse(session.state.hasPendingWord)
        }
    }

    @MainActor
    func testExplicitFinishBeforeMovementAndCancellationDoNotEmitScrubSpace() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        let scrub = session.beginInput()
        XCTAssertEqual(session.perform(.move(-1), token: scrub).feedback, .finishPendingWord)
        XCTAssertTrue(host.writes.isEmpty)

        session.perform(.finishComposition, token: scrub)
        session.perform(.move(-1), token: scrub)
        XCTAssertEqual(host.writes, [.insertion("ك"), .move(-1)])

        let heldDelete = session.beginInput()
        session.perform(.cancel)
        session.perform(.backspace, token: heldDelete)
        XCTAssertEqual(host.writes, [.insertion("ك"), .move(-1)])
    }

    @MainActor
    func testDeactivateDiscardsPendingAndRejectsOldTimersThroughReactivation() async {
        let host = InputFakeDocument()
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        let preview = session.perform(.text("ك"))
        let held = session.beginInput()
        XCTAssertEqual(session.refresh().pendingText, preview.pendingText)
        session.deactivate()
        XCTAssertNil(session.beginInput())
        session.perform(.returnKey)
        XCTAssertFalse(session.refresh().hasPendingWord)

        XCTAssertEqual(session.activate().mode, .full)
        session.perform(.backspace, token: held)
        session.perform(.chooseCandidate(mode: .full, revision: preview.revision))
        XCTAssertTrue(host.writes.isEmpty)
    }

    @MainActor
    func testMissingAndInvalidPredictionFallBackToRawAndNeverRecomputeAtCommit() async {
        let host = InputFakeDocument()
        var available = false
        var resultIsValid = false
        var requests: [String] = []
        let session = KeyboardInputSession(proxy: host, predictionAvailable: { available }) { raw in
            requests.append(raw)
            return resultIsValid
                ? syntheticPrediction(raw)
                : VocalizedForms(raw: raw, full: "بَ", internalOnly: raw)
        }
        session.perform(.selectMode(.full))
        XCTAssertEqual(session.perform(.text("ك")).feedback, .predictionUnavailable)
        XCTAssertTrue(requests.isEmpty)

        available = true
        XCTAssertEqual(session.refreshPrediction().feedback, .invalidPrediction)
        XCTAssertEqual(requests, ["ك"])
        XCTAssertEqual(session.state.pendingText, "ك")

        resultIsValid = true
        session.perform(.space)
        XCTAssertEqual(requests, ["ك"])
        XCTAssertEqual(host.writes, [.insertion("ك ")])
    }

    @MainActor
    func testSelectionPreservesManualOrderAndRejectsCanonicallyEqualReplacement() async {
        let raw = "ك\u{0651}\u{064e}ت"
        let normalized = "ك\u{064e}\u{0651}ت"
        XCTAssertEqual(raw, normalized)
        let host = InputFakeDocument(selectedText: raw)
        let session = makeSession(host) { _ in
            VocalizedForms(raw: raw, full: normalized + "\u{064e}", internalOnly: raw)
        }
        let rejected = session.refresh()
        XCTAssertEqual(rejected.feedback, .invalidPrediction)
        XCTAssertTrue(rejected.candidates.isEmpty)

        let preserving = makeSession(host)
        let old = preserving.refresh()
        let oldTap = preserving.beginInput()
        assertBytes(old.candidates.first?.text, raw + "\u{064e}")
        host.selectedText = normalized
        preserving.perform(.chooseCandidate(mode: .full, revision: old.revision), token: oldTap)
        XCTAssertTrue(host.writes.isEmpty)
        assertBytes(preserving.state.candidates.first?.text, normalized + "\u{064e}")
    }

    @MainActor
    func testDelayedCandidateChangesRevisionAndCannotWriteAfterCancellation() async {
        let host = InputFakeDocument()
        var ready = false
        let session = makeSession(host) { raw in
            ready ? syntheticPrediction(raw) : nil
        }
        session.perform(.selectMode(.full))
        let old = session.perform(.text("ك"))
        XCTAssertEqual(old.feedback, .invalidPrediction)
        XCTAssertEqual(old.pendingText, "ك")
        ready = true
        let visible = session.refreshPrediction()
        XCTAssertEqual(visible.pendingText, "كَ")
        XCTAssertNotEqual(visible.revision, old.revision)
        session.perform(.chooseCandidate(mode: .literal, revision: old.revision))
        XCTAssertTrue(host.writes.isEmpty)

        host.documentID = UUID()
        session.refreshPrediction()
        session.perform(.chooseCandidate(mode: .full, revision: visible.revision))
        XCTAssertFalse(session.state.hasPendingWord)
        XCTAssertTrue(host.writes.isEmpty)
    }

    @MainActor
    func testRealEngineCommitsOnlyTheCurrentWordAndRespectsTheLastManualEdit() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let host = InputFakeDocument()
        let session = makeSession(host, predict: engine.forms(for:))
        session.perform(.selectMode(.full))
        for letter in "كتب" { session.perform(.text(String(letter))) }
        assertBytes(session.state.pendingText, "كَتَبَ")
        XCTAssertTrue(host.writes.isEmpty)
        session.perform(.space)
        assertBytes(host.before, "كَتَبَ ")
        for letter in "الكتاب" { session.perform(.text(String(letter))) }
        session.perform(.mark("ُ"))
        let preview = try XCTUnwrap(session.state.pendingText)
        XCTAssertTrue(preview.unicodeScalars.last == "ُ")
        session.perform(.returnKey)
        XCTAssertEqual(host.writes, [.insertion("كَتَبَ "), .insertion(preview)])
        assertBytes(host.before, "كَتَبَ " + preview)
        XCTAssertFalse(session.state.hasPendingWord)
    }

    @MainActor
    func testRealEnginePreviewOfSelectionLeavesItsDelimitersAlone() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let host = InputFakeDocument()
        host.before = "· "
        host.selectedText = "السلام عليكم"
        host.after = " ·"
        let session = makeSession(host, predict: engine.forms(for:))
        let state = session.activate()
        XCTAssertTrue(host.writes.isEmpty)
        let candidate = try XCTUnwrap(state.candidates.first(where: { $0.mode == .full }))
        assertBytes(candidate.text, "اَلسَّلَامُ عَلَيْكُمْ")
        session.perform(.chooseCandidate(mode: .full, revision: state.revision))
        assertBytes(host.before, "· " + candidate.text)
        assertBytes(host.after, " ·")
        XCTAssertEqual(host.writes, [.insertion(candidate.text)])
    }

    @MainActor
    private func makeSession(
        _ host: InputFakeDocument,
        predict: @escaping (String) -> VocalizedForms? = syntheticPrediction
    ) -> KeyboardInputSession {
        KeyboardInputSession(proxy: host, predict: predict)
    }

    private func assertBytes(
        _ actual: String?, _ expected: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(actual.map { Array($0.utf8) }, Array(expected.utf8), file: file, line: line)
    }
}

private func syntheticPrediction(_ source: String) -> VocalizedForms {
    let letters = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة")
    let full = source.map { character in
        letters.contains(character) ? String(character) + "\u{064e}" : String(character)
    }.joined()
    return VocalizedForms(raw: source, full: full, internalOnly: source)
}

@MainActor
private final class InputFakeDocument: KeyboardDocumentProxy {
    enum Behavior: Equatable { case echoing, ignoring, immediateCommit, normalizing, delayed }

    enum Write: Equatable {
        case insert([UInt8])
        case delete
        case move(Int)

        static func insertion(_ text: String) -> Self { .insert(Array(text.utf8)) }
    }

    var documentID: UUID? = UUID()
    var before: String?
    var after: String?
    var selectedText: String?
    var hasTextOverride: Bool?
    var traits = KeyboardInputTraits()
    var onRead: (() -> Void)?
    var onWrite: (() -> Void)?
    private(set) var readCount = 0
    private(set) var writes: [Write] = []

    private let behavior: Behavior
    private var delayedWrites: [Write] = []

    init(
        before: String? = "",
        after: String? = "",
        selectedText: String? = nil,
        behavior: Behavior = .echoing
    ) {
        self.before = before
        self.after = after
        self.selectedText = selectedText
        self.behavior = behavior
    }

    func read() -> KeyboardDocumentSnapshot {
        readCount += 1
        onRead?()
        let hasText = [before, selectedText, after].compactMap { $0 }.contains { !$0.isEmpty }
        return KeyboardDocumentSnapshot(
            documentID: documentID,
            hasText: hasTextOverride ?? hasText,
            before: before,
            after: after,
            selectedText: selectedText,
            traits: traits
        )
    }

    func insertText(_ text: String) { receive(.insertion(text)) }
    func deleteBackward() { receive(.delete) }
    func adjustTextPosition(byCharacterOffset offset: Int) { receive(.move(offset)) }

    func deliverDelayedWrites() {
        let queued = delayedWrites
        delayedWrites.removeAll()
        for write in queued { apply(write) }
    }

    private func receive(_ write: Write) {
        writes.append(write)
        switch behavior {
        case .echoing, .immediateCommit, .normalizing:
            apply(write)
        case .delayed:
            delayedWrites.append(write)
        case .ignoring:
            break
        }
        onWrite?()
    }

    private func apply(_ write: Write) {
        switch write {
        case let .insert(bytes):
            let text = String(decoding: bytes, as: UTF8.self)
            before = (before ?? "") + (behavior == .normalizing ? text.precomposedStringWithCanonicalMapping : text)
            selectedText = nil
        case .delete:
            if selectedText?.isEmpty == false {
                selectedText = nil
            } else if let before, !before.isEmpty {
                self.before = String(before.dropLast())
            }
        case let .move(offset):
            if offset < 0, let last = before?.last {
                before?.removeLast()
                after = String(last) + (after ?? "")
            } else if offset > 0, let first = after?.first {
                after?.removeFirst()
                before = (before ?? "") + String(first)
            }
            selectedText = nil
        }
    }
}
