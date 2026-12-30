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
    func testHostMayDeleteAnArabicCombiningMarkBeforeTheBase() async {
        let host = InputFakeDocument(before: "أبَ")
        let session = makeSession(host)
        let held = session.beginInput()
        host.onWrite = {
            if host.writes.count == 1 { host.before = "أب" }
            _ = session.proxyDidChange()
        }
        let afterMark = session.perform(.backspace, token: held)
        XCTAssertNil(afterMark.feedback)
        assertBytes(host.before, "أب")
        session.perform(.backspace, token: held)
        assertBytes(host.before, "أ")
        XCTAssertEqual(host.writes, [.delete, .delete])
        host.onWrite = nil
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
            XCTAssertEqual(session.perform(.selectMode(.full)).feedback, .fieldRestricted)
            XCTAssertNil(session.perform(.text("ت")).feedback)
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
    func testContextUsesAtMostTwoCompleteWordsWithExactManualMarks() async {
        let contexts = [
            ("قبل  السلام عليكم  ", "السلام عليكم ل"),
            ("قبل  السَّلَامُ عَلَيْكُمْ  ", "السَّلَامُ عَلَيْكُمْ ل"),
            (String(repeating: "س", count: 120) + " السَّلَامُ ", "السَّلَامُ ل"),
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
            XCTAssertEqual(requests.count, 1)
            assertBytes(requests.first, request)
            XCTAssertEqual(session.state.pendingText, "لَ")
            session.perform(.space)
            XCTAssertEqual(host.writes, [.insertion("لَ ")])
            assertBytes(host.before, before + "لَ ")
        }
    }

    @MainActor
    func testMarkedPassiveInformsEndingsWithoutChangingAcceptedWord() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let host = InputFakeDocument(before: "كُتِبَ ")
        let session = makeSession(host, predict: { engine.keyboardForms(for: $0) })
        session.perform(.selectMode(.endings))
        for letter in "الدرس" { session.perform(.text(String(letter))) }
        let preview = session.state
        assertBytes(preview.pendingText, "الدرسُ")
        XCTAssertTrue(host.writes.isEmpty)
        let full = try XCTUnwrap(preview.candidates.first { $0.mode == .full })
        XCTAssertEqual(full.text, "الدَّرْسُ")
        session.perform(.returnKey)
        XCTAssertEqual(host.writes, [.insertion("الدرسُ")])
        assertBytes(host.before, "كُتِبَ الدرسُ")
    }

    @MainActor
    func testAlternativeHasItsOwnIdentityAndCannotCrossAnEditOrRefresh() async throws {
        let host = InputFakeDocument()
        let session = makeSession(host) { raw in
            guard raw == "علم" else { return syntheticPrediction(raw) }
            return VocalizedForms(raw: raw, full: "عِلْمٌ", internalOnly: "عِلْم", endings: "علمٌ",
                                  alternatives: ["عِلْمٌ", "علم", "عَلَمٌ", "عَلَمٌ", "كتب", "عَلِمَ"])
        }
        session.perform(.selectMode(.endings))
        for letter in "علم" { session.perform(.text(String(letter))) }
        let old = session.state
        assertBytes(old.pendingText, "علمٌ")
        XCTAssertEqual(old.candidates.filter(\.isReading).map(\.text), ["عَلَمٌ", "عَلِمَ"])
        let second = try XCTUnwrap(old.candidates.last?.variant)
        session.refreshPrediction()
        session.perform(.chooseCandidate(mode: .full, revision: old.revision, variant: second))
        let stale = session.state.revision
        session.perform(.backspace)
        session.perform(.text("م"))
        session.perform(.chooseCandidate(mode: .full, revision: stale, variant: second))
        XCTAssertTrue(host.writes.isEmpty)
        let choose = KeyboardInputAction.chooseCandidate(mode: .full, revision: session.state.revision, variant: second)
        session.perform(choose)
        session.perform(choose)
        XCTAssertEqual(host.writes, [.insertion("عَلِمَ")])
        XCTAssertEqual(session.state.mode, .endings)
    }

    @MainActor
    func testManualAndEmptyLocksApplyAcrossModesAndAlternatives() async throws {
        let host = InputFakeDocument()
        let session = makeSession(host) { raw in
            guard raw == "علِم" else { return syntheticPrediction(raw) }
            return VocalizedForms(raw: raw, full: "عَلِمَ", internalOnly: "عَلِم", endings: "علِمَ",
                                  alternatives: ["عُلِمَ", "عَلَمٌ", "عُلِمُ", "عُلِمُ ب"])
        }
        session.perform(.selectMode(.full))
        session.perform(.text("ع"))
        session.perform(.mark("َ"))
        session.perform(.mark("َ"))
        session.perform(.text("ل"))
        session.perform(.mark("ِ"))
        session.perform(.text("م"))
        for mode in [VowelMode.full, .internalOnly, .endings] {
            session.perform(.selectMode(mode))
            let state = session.refreshPrediction()
            assertBytes(state.pendingRawText, "علِم")
            XCTAssertEqual(state.candidates.filter(\.isReading).map(\.text), ["علِمُ"])
            XCTAssertTrue(state.candidates.allSatisfy { $0.text.utf8.starts(with: "علِم".utf8) })
        }
        let index = try XCTUnwrap(session.state.candidates.last?.variant)
        session.perform(.chooseCandidate(mode: .full, revision: session.state.revision, variant: index))
        XCTAssertEqual(host.writes, [.insertion("علِمُ")])
    }

    @MainActor
    func testPartialSelectionCompletesOnlyMissingMarksAndOffersFinalOccurrence() async throws {
        let host = InputFakeDocument(before: "كَتَبَ ", after: " هنا", selectedText: "دّ  علم،")
        let session = makeSession(host) { raw in
            XCTAssertTrue(raw.utf8.elementsEqual("كَتَبَ دّ  علم،".utf8))
            return VocalizedForms(raw: raw, full: "كَتَبَ دَّ  عِلْمٌ،", internalOnly: "كَتَبَ دّ  عِلْم،",
                                  endings: "كَتَبَ دَّ  علمٌ،", alternatives: ["عَلَمٌ", "حَلَمٌ", "علم ب"])
        }
        let state = session.refresh()
        assertBytes(state.candidates.first?.text, "دَّ  عِلْمٌ،")
        let completion = try XCTUnwrap(state.candidates.first { $0.variant == .completion })
        assertBytes(completion.text, "دّ  عِلْمٌ،")
        let alternatives = state.candidates.filter(\.isReading)
        XCTAssertEqual(alternatives.count, 1)
        let choice = try XCTUnwrap(alternatives.first)
        assertBytes(choice.text, "دَّ  عَلَمٌ،")
        XCTAssertTrue(host.writes.isEmpty)
        session.perform(.chooseCandidate(mode: choice.mode, revision: state.revision, variant: choice.variant))
        XCTAssertEqual(host.writes, [.insertion("دَّ  عَلَمٌ،")])
        assertBytes(host.before, "كَتَبَ دَّ  عَلَمٌ،")
        assertBytes(host.after, " هنا")
    }

    @MainActor
    func testFillOnlyIsExplicitAndKeepsAnAlreadyMarkedLetterByteExact() async {
        let host = InputFakeDocument(before: "· ", after: " ·", selectedText: "دّرس")
        let session = makeSession(host) { raw in
            VocalizedForms(raw: raw, full: "دَّرْسُ", internalOnly: "دَّرْس", endings: "دّرسُ")
        }
        let state = session.refresh()
        XCTAssertTrue(host.writes.isEmpty)
        session.perform(.chooseCandidate(mode: .full, revision: state.revision, variant: .completion))
        XCTAssertEqual(host.writes, [.insertion("دّرْسُ")])
        assertBytes(host.before, "· دّرْسُ")
        assertBytes(host.after, " ·")
    }

    @MainActor
    func testMalformedEndingsOrChangedPrecedingMarksCannotAuthorizeReplacement() async {
        for bad in ["كَتَبَ الدرسُ", "كُتِبَ الدرسُُ", "كُتِبَ الدرسُ ", "كُتِبَ درسُ"] {
            let host = InputFakeDocument(before: "كُتِبَ ", selectedText: "الدرس")
            let session = makeSession(host) { raw in
                VocalizedForms(raw: raw, full: raw + "ُ", internalOnly: raw, endings: bad)
            }
            let state = session.refresh()
            XCTAssertEqual(state.feedback, .invalidPrediction)
            XCTAssertTrue(state.candidates.isEmpty)
            session.perform(.chooseCandidate(mode: .endings, revision: state.revision))
            XCTAssertTrue(host.writes.isEmpty)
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
        XCTAssertTrue(requests.contains("لَلَهَ للهِ"))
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
    func testRefreshReplacesTheEndingsPreviewAndNeverAcceptsAnOldReading() async throws {
        let host = InputFakeDocument(before: "على ")
        var ready = false
        let session = KeyboardInputSession(proxy: host, predictionAvailable: { ready }) { raw in
            VocalizedForms(raw: raw, full: "عَلَى الطَّالِبِ", internalOnly: "عَلَى الطَّالِب",
                           endings: "على الطالبِ", alternatives: ["الطَّالِبُ"])
        }
        session.perform(.selectMode(.endings))
        for letter in "الطالب" { session.perform(.text(String(letter))) }
        assertBytes(session.state.pendingText, "الطالب")
        ready = true
        let suggested = session.refreshPrediction()
        assertBytes(suggested.pendingText, "الطالبِ")
        let alternative = try XCTUnwrap(suggested.candidates.last?.variant)
        ready = false
        XCTAssertEqual(session.refreshPrediction().feedback, .predictionUnavailable)
        session.perform(.chooseCandidate(mode: .full, revision: suggested.revision, variant: alternative))
        XCTAssertTrue(host.writes.isEmpty)
        ready = true
        session.refreshPrediction()
        session.perform(.space, token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("الطالبِ ")])
        assertBytes(host.before, "على الطالبِ ")
    }

    @MainActor
    func testSelectionKeepOriginalDoesNotWriteAndQueuedReturnCannotSubmitAChoice() async {
        for mode in [VowelMode.full, .literal] {
            let host = InputFakeDocument(selectedText: "كتب")
            let session = makeSession(host)
            let state = session.refresh()
            let held = session.beginInput()
            session.perform(.chooseCandidate(mode: mode, revision: state.revision))
            session.perform(.returnKey, token: held)
            XCTAssertEqual(host.writes, mode == .literal ? [] : [.insertion("كَتَبَ")])
            XCTAssertTrue(session.state.candidates.isEmpty)
        }
    }

    @MainActor
    func testCompatibleCompletionHonorsAnExplicitRemovalAndUndo() async {
        let host = InputFakeDocument()
        let session = makeSession(host) { raw in
            let predicted = raw.utf8.elementsEqual("دّ".utf8) ? "دَّ" : raw
            return VocalizedForms(raw: raw, full: predicted, internalOnly: raw, endings: predicted)
        }
        session.perform(.selectMode(.full))
        session.perform(.text("د"))
        session.perform(.mark("ّ"))
        assertBytes(session.state.pendingText, "دَّ")
        session.perform(.mark("َ"))
        session.perform(.mark("َ"))
        assertBytes(session.refreshPrediction().pendingText, "دّ")
        assertBytes(session.perform(.selectMode(.endings)).pendingText, "دّ")
        assertBytes(session.perform(.backspace).pendingText, "دَّ")
        XCTAssertTrue(host.writes.isEmpty)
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
    func testExplicitSelectionWithAnInternalStretchKeepsItsPosition() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let host = InputFakeDocument(before: "«", after: "»", selectedText: "في كتـابه")
        let session = makeSession(host) { engine.keyboardForms(for: $0) }
        let proposal = session.activate()
        let candidate = try XCTUnwrap(proposal.candidates.first { $0.mode == .full })
        assertBytes(candidate.text, "فِي كِتَـابِهِ")
        XCTAssertTrue(host.writes.isEmpty)
        session.perform(.chooseCandidate(mode: .full, revision: proposal.revision))
        assertBytes(host.before, "«فِي كِتَـابِهِ")
        assertBytes(host.after, "»")
        XCTAssertEqual(host.writes.count, 1)
        for incomplete in ["ـكتاب", "كتابـ", "في ـكتاب", "كتـُابه", "كتـ،ابه", "ك\u{200d}تاب"] {
            let partial = InputFakeDocument(before: "«", after: "»", selectedText: incomplete)
            let limited = makeSession(partial) { _ in XCTFail("Requested a partial form"); return nil }
            XCTAssertTrue(limited.activate().candidates.isEmpty, incomplete)
            XCTAssertTrue(partial.writes.isEmpty)
        }
    }

    @MainActor
    func testBoundedVerseSelectionsDoNotSilentlyReplaceAnyText() async throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let table = try XCTUnwrap(ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin")))
        let prefix = ArabicProviders.keyboard()
        XCTAssertEqual(prefix != nil, ArabicProviders.keyboardPin != nil)
        var requests = 0
        for id in ["1:5","35:28","36:39","84:1","112:3"] {
            let selected = try XCTUnwrap(ArabicWitness.shared.illustration(id)).text
            XCTAssertLessThanOrEqual(selected.utf16.count, KeyboardDocumentSnapshot.selectionLimit)
            let host = InputFakeDocument(before: "«", after: "»", selectedText: selected)
            let session = makeSession(host) { input in
                requests += 1
                self.assertBytes(input, selected)
                return engine.keyboardForms(for: input, scorer: table, predictor: prefix)
            }
            let proposal = session.activate()
            XCTAssertTrue(host.writes.isEmpty)
            for suggestion in proposal.candidates {
                XCTAssertTrue(KeyboardArabicEditing.validSelectionForm(suggestion.text, source: selected), id)
            }
            if !proposal.candidates.isEmpty {
                XCTAssertTrue(proposal.candidates.contains { $0.mode == .literal && $0.text.utf8.elementsEqual(selected.utf8) })
                session.perform(.chooseCandidate(mode: .literal, revision: proposal.revision))
            }
            XCTAssertTrue(host.writes.isEmpty, id)
            assertBytes(host.selectedText, selected)
            assertBytes(host.before, "«")
            assertBytes(host.after, "»")
        }
        XCTAssertEqual(requests, 5)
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
    func testDelegateCallbacksReconcileExpectedDeleteButCancelUnexpectedRepeats() async {
        for transition in ["expected", "selection", "caret", "identity"] {
            let host = InputFakeDocument(before: "ابت", after: "ثج")
            let session = makeSession(host)
            let held = session.beginInput()
            let generation = session.state.generation
            host.onWrite = { [weak host, weak session] in
                guard let host, let session else { return }
                if host.writes.count == 1 {
                    switch transition {
                    case "selection":
                        host.selectedText = host.before
                        host.before = ""
                    case "caret":
                        host.before = "ا"
                        host.after = "بثج"
                    case "identity":
                        host.documentID = UUID()
                    default:
                        break
                    }
                }
                XCTAssertTrue(session.isPerformingProxyOperation)
                session.proxyDidChange()
                session.proxyDidChange()
            }

            session.perform(.backspace, token: held)
            session.perform(.backspace, token: held)
            if transition == "expected" {
                XCTAssertEqual(session.state.generation, generation)
                XCTAssertEqual(host.writes, [.delete, .delete])
                XCTAssertEqual(host.before, "ا")
            } else {
                XCTAssertNotEqual(session.state.generation, generation, transition)
                XCTAssertEqual(host.writes, [.delete], transition)
            }
            if transition == "selection" { XCTAssertEqual(host.selectedText, "اب") }
        }
    }

    @MainActor
    func testVerifiedDragCanReceiveItsDelayedSelectionEchoButNotAnExternalEdit() async {
        let host = InputFakeDocument(before: "كتب كتب")
        let session = makeSession(host)
        let token = session.beginInput()
        for _ in 0..<4 {
            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: token)
            _ = session.proxyDidChange(duringCursorDrag: true)
        }
        XCTAssertEqual(host.writes, [.move(-1), .move(-1), .move(-1), .move(-1)])
        assertBytes(host.before, "كتب")
        assertBytes(host.after, " كتب")
        host.selectedText = "ب"
        _ = session.proxyDidChange(duringCursorDrag: true)
        session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: token)
        XCTAssertEqual(host.writes.count, 4)
        XCTAssertEqual(host.selectedText, "ب")
    }

    @MainActor
    func testDragEchoIsOneShotAndNeverAppliesAfterRelease() async {
        for holding in [true, false] {
            let host = InputFakeDocument(before: "كتب")
            let session = makeSession(host)
            let token = session.beginInput()
            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: token)
            let generation = session.state.generation
            _ = session.proxyDidChange(duringCursorDrag: holding)
            if holding {
                XCTAssertEqual(session.state.generation, generation)
                _ = session.proxyDidChange(duringCursorDrag: true)
            }
            XCTAssertNotEqual(session.state.generation, generation)
            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: token)
            XCTAssertEqual(host.writes, [.move(-1)])
        }
    }

    @MainActor
    func testDelegateCallbacksReconcileExpectedScrubButCancelUnexpectedSteps() async {
        for transition in ["expected", "selection", "caret", "identity"] {
            let host = InputFakeDocument(before: "ابتث", after: "ج")
            let session = makeSession(host)
            let held = session.beginInput()
            let generation = session.state.generation
            host.onWrite = { [weak host, weak session] in
                guard let host, let session else { return }
                if host.writes.count == 1 {
                    switch transition {
                    case "selection":
                        host.selectedText = "ث"
                        host.after = "ج"
                    case "caret":
                        host.before = "ا"
                        host.after = "بتثج"
                    case "identity":
                        host.documentID = UUID()
                    default:
                        break
                    }
                }
                session.proxyDidChange()
            }

            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: held)
            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: held)
            XCTAssertEqual(host.writes, transition == "expected" ? [.move(-1), .move(-1)] : [.move(-1)])
            XCTAssertEqual(session.state.generation == generation, transition == "expected")
        }
    }

    @MainActor
    func testDelegateCallbackOutsideWriteCancelsHeldActionsEvenWithIdenticalAnchors() async {
        let host = InputFakeDocument(before: " ")
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        let pending = session.perform(.text("ك"))
        let held = session.beginInput()
        XCTAssertEqual(session.refresh().revision, pending.revision)

        session.proxyDidChange()
        session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: held)
        session.perform(.backspace, token: held)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertFalse(session.state.hasPendingWord)
    }

    @MainActor
    func testScrubMovesOnlyAfterThePendingInsertionIsObservedAtItsAnchor() async {
        for behavior in [
            InputFakeDocument.Behavior.echoing, .ignoring, .delayed, .normalizing
        ] {
            let host = InputFakeDocument(before: "ب ", after: " ،", behavior: behavior)
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            session.perform(.text("ك"))
            session.perform(.mark("\u{0651}"))
            let pending = session.perform(.mark("\u{064e}"))
            let held = session.beginInput()
            let otherTouch = session.beginInput()
            host.onWrite = { [weak session] in _ = session?.proxyDidChange() }

            let scrub = session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: held)
            XCTAssertFalse(scrub.hasPendingWord)
            let insertion = InputFakeDocument.Write.insertion("ك\u{0651}\u{064e}")
            if behavior == .echoing {
                XCTAssertEqual(host.writes, [insertion, .move(-1)])
                XCTAssertEqual(scrub.generation, pending.generation)
                session.perform(.scrub(offset: 1, finishingPendingRevision: nil), token: otherTouch)
                XCTAssertEqual(host.writes, [insertion, .move(-1)])
                session.perform(.scrub(offset: 1, finishingPendingRevision: nil), token: held)
                XCTAssertEqual(host.writes, [insertion, .move(-1), .move(1)])
            } else {
                XCTAssertEqual(scrub.feedback, .documentChanged)
                XCTAssertNotEqual(scrub.generation, pending.generation)
                if behavior == .delayed {
                    host.deliverDelayedWrites()
                    session.proxyDidChange()
                }
                session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: held)
                XCTAssertEqual(host.writes, [insertion])
            }
        }
    }

    @MainActor
    func testRedirectedPendingScrubNeverMovesEitherField() async {
        for redirect in ["different field", "same field caret", "same field selection"] {
            let host = InputFakeDocument(before: "ب ", after: " ،")
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            let pending = session.perform(.text("ك"))
            let held = session.beginInput()
            host.onWrite = { [weak host, weak session] in
                guard let host, let session else { return }
                switch redirect {
                case "different field":
                    host.documentID = UUID()
                case "same field caret":
                    host.before = "ب "
                    host.after = "ك ،"
                default:
                    host.selectedText = "ك"
                    host.before = "ب "
                }
                session.proxyDidChange()
            }

            session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: held)
            session.perform(.scrub(offset: -1, finishingPendingRevision: nil), token: held)
            XCTAssertEqual(host.writes, [.insertion("ك")], redirect)
            XCTAssertNotEqual(session.state.generation, pending.generation, redirect)
        }
    }

    @MainActor
    func testRollingHostKeepsOverlappingLettersAndExactManualMarks() async {
        for limit in [2, 3, 5, 11] {
            let prefix = String(repeating: "س", count: limit) + "ابج"
            let host = InputFakeDocument(before: prefix, after: " ،")
            host.beforeCharacterLimit = limit
            let session = makeSession(host)
            let first = session.beginInput()
            let second = session.beginInput()
            let mark = session.beginInput()
            let last = session.beginInput()
            let generation = session.state.generation
            host.onWrite = { [weak session] in _ = session?.proxyDidChange() }

            session.perform(.text("د"), token: first)
            session.perform(.text("ر"), token: second)
            session.perform(.mark("\u{064e}"), token: mark)
            session.perform(.text("ز"), token: last)

            XCTAssertEqual(host.writes, [.insertion("د"), .insertion("ر"), .insertion("\u{064e}"), .insertion("ز")])
            assertBytes(host.before, prefix + "درَز")
            XCTAssertEqual(session.state.generation, generation)
            XCTAssertNil(session.state.feedback)
        }
    }

    @MainActor
    func testRollingHostWithoutUnchangedOverlapCannotAuthorizeScrub() async {
        let host = InputFakeDocument(before: "ب ", after: " ،")
        host.beforeCharacterLimit = 1
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        let pending = session.perform(.text("ك"))
        let touch = session.beginInput()
        let result = session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: touch)
        XCTAssertEqual(result.feedback, .documentChanged)
        XCTAssertEqual(host.writes, [.insertion("ك")])
    }

    @MainActor
    func testTruncatedEchoCannotAuthorizeScrubbingPastAPendingWord() async throws {
        let host = InputFakeDocument(before: "ب ", after: " ،")
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        for _ in 0..<32 {
            session.perform(.text("ل"))
            session.perform(.mark("\u{0651}"))
            session.perform(.mark("\u{064e}"))
            session.perform(.mark("\u{0670}"))
        }
        let pending = session.state
        let touch = session.beginInput()
        let raw = try XCTUnwrap(pending.pendingRawText)
        XCTAssertEqual(raw.utf16.count, 128)
        let result = session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: touch)
        XCTAssertEqual(result.feedback, .documentChanged)
        XCTAssertEqual(host.writes, [.insertion(raw)])
    }

    @MainActor
    func testDelimitersFreezeTheTouchDownPreviewAcrossEngineAvailabilityChanges() async {
        for startedReady in [false, true] {
            for (action, delimiter) in [
                (KeyboardInputAction.space, " "), (.text("،"), "،"), (.text("١"), "١")
            ] {
                let host = InputFakeDocument()
                var ready = startedReady
                let session = KeyboardInputSession(proxy: host, predictionAvailable: { ready }, predict: syntheticPrediction)
                session.perform(.selectMode(.full))
                for letter in "كتب" { session.perform(.text(String(letter))) }
                let shown = startedReady ? "كَتَبَ" : "كتب"
                XCTAssertEqual(session.state.pendingText, shown)
                let touch = session.beginInput()
                let beforeRefresh = session.state.revision

                ready.toggle()
                XCTAssertNotEqual(session.refreshPrediction().revision, beforeRefresh)
                session.perform(action, token: touch)
                XCTAssertEqual(host.writes, [.insertion(shown + delimiter)])
            }
        }
    }

    @MainActor
    func testEarlierQueuedLetterIsIncludedWhenDelimiterTouchSnapshotHasAnOlderWord() async {
        let host = InputFakeDocument()
        var ready = false
        let session = KeyboardInputSession(proxy: host, predictionAvailable: { ready }, predict: syntheticPrediction)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        let earlierLetter = session.beginInput()
        let delimiter = session.beginInput()
        ready = true
        session.refreshPrediction()
        session.perform(.text("ت"), token: earlierLetter)
        session.perform(.space, token: delimiter)
        XCTAssertEqual(host.writes, [.insertion("كَتَ ")])
    }

    @MainActor
    func testScrubAcceptsTheSameRawRevisionAcrossPredictionRefreshButRejectsQueuedEdits() async {
        let host = InputFakeDocument(before: "ب ")
        var ready = false
        let session = KeyboardInputSession(proxy: host, predictionAvailable: { ready }, predict: syntheticPrediction)
        session.perform(.selectMode(.full))
        let pending = session.perform(.text("ك"))
        let earlierLetter = session.beginInput()
        let originalTouch = session.beginInput()
        ready = true
        let readyPreview = session.refreshPrediction()
        let readyTouch = session.beginInput()
        session.perform(.text("ت"), token: earlierLetter)
        session.perform(.scrub(offset: -1, finishingPendingRevision: readyPreview.revision), token: readyTouch)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(session.state.pendingRawText, "كت")

        session.perform(.backspace)
        session.perform(.scrub(offset: -1, finishingPendingRevision: pending.revision), token: originalTouch)
        XCTAssertTrue(host.writes.isEmpty, "Undo restored the bytes, but not the old editing revision.")
        let current = session.state
        let currentTouch = session.beginInput()
        ready = false
        session.refreshPrediction()
        session.perform(.scrub(offset: -1, finishingPendingRevision: current.revision), token: currentTouch)
        XCTAssertEqual(host.writes, [.insertion("ك"), .move(-1)])
    }

    @MainActor
    func testSelectionRequiresCompleteGraphemesAtBothContextEdges() async {
        for (before, selected, after) in [
            ("\r", "\nكتب", ""),
            ("", "كتب\r", "\n"),
            ("🇦", "🇧 كتب", ""),
            ("", "كتب 🇦", "🇧"),
            ("✈", "\u{fe0f} كتب", ""),
            ("", "كتب ✈", "\u{fe0f}"),
            (String(repeating: "🇦", count: 60), "🇧 كتب", "")
        ] {
            let host = InputFakeDocument(before: before, after: after, selectedText: selected)
            let session = makeSession(host)
            let state = session.refresh()
            XCTAssertEqual(state.feedback, .contextUnavailable)
            XCTAssertTrue(state.candidates.isEmpty)
            session.perform(.chooseCandidate(mode: .full, revision: state.revision))
            XCTAssertTrue(host.writes.isEmpty)
        }

        for (before, selected, after, predicted) in [
            ("", "\r\nكتب", "", "\r\nكَتَبَ"),
            ("", "كتب\r\n", "", "كَتَبَ\r\n"),
            ("🇦🇧", "🇨🇩 كتب", "", "🇨🇩 كَتَبَ"),
            ("", "كتب 🇦🇧", "🇨🇩", "كَتَبَ 🇦🇧"),
            ("✈️ ", "كتب", " ✈️", "كَتَبَ")
        ] {
            let host = InputFakeDocument(before: before, after: after, selectedText: selected)
            let session = makeSession(host)
            let state = session.refresh()
            XCTAssertEqual(state.candidates.first?.text, predicted)
            session.perform(.chooseCandidate(mode: .full, revision: state.revision))
            XCTAssertEqual(host.writes, [.insertion(predicted)])
        }
    }

    @MainActor
    func testCaptureThatDiscoversStalePendingWordCannotWriteOnItsBehalf() async {
        for action in [
            KeyboardInputAction.backspace, .returnKey, .finishComposition, .space,
            .text("،"), .text("١"), .move(-1), .scrub(offset: -1, finishingPendingRevision: nil)
        ] {
            let host = InputFakeDocument(before: "ب ")
            let session = makeSession(host)
            session.perform(.selectMode(.full))
            let pending = session.perform(.text("ك"))
            host.before = ""
            host.selectedText = "ب"
            host.after = " "

            let staleTouch = session.beginInput()
            XCTAssertFalse(session.state.hasPendingWord)
            XCTAssertNotEqual(session.state.generation, pending.generation)
            session.perform(action, token: staleTouch)
            session.perform(.backspace, token: staleTouch)
            XCTAssertTrue(host.writes.isEmpty, String(describing: action))
            XCTAssertEqual(host.selectedText, "ب")

            session.perform(.backspace, token: session.beginInput())
            XCTAssertEqual(host.writes, [.delete])
        }
    }

    @MainActor
    func testPrintableLetterCanUseTheAnchorDiscoveredDuringCapture() async {
        let host = InputFakeDocument(before: "ب ")
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        host.before = ""
        host.selectedText = "ب"
        host.after = " "

        session.perform(.text("ت"), token: session.beginInput())
        XCTAssertEqual(host.writes, [.insertion("ت")])
        XCTAssertEqual(host.before, "ت")
    }

    @MainActor
    func testHeldDeleteCannotCrossFromPendingUndoIntoNewSelection() async {
        let host = InputFakeDocument(before: "ب ")
        let session = makeSession(host)
        session.perform(.selectMode(.full))
        session.perform(.text("ك"))
        let held = session.beginInput()
        XCTAssertFalse(session.perform(.backspace, token: held).hasPendingWord)
        XCTAssertTrue(host.writes.isEmpty)

        host.before = ""
        host.selectedText = "ب"
        host.after = " "
        session.perform(.backspace, token: held)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(host.selectedText, "ب")
    }

    @MainActor
    func testDifferentOversizedSelectionsInvalidateHeldDeleteAndReplacement() async {
        let original = String(repeating: "ت", count: 1_031)
        for index in [0, 515, 1_030] {
            for staleAction in [KeyboardInputAction.backspace, .text("ج")] {
                let host = InputFakeDocument(before: " ", after: " ", selectedText: original)
                let session = makeSession(host)
                let held = session.beginInput()
                XCTAssertEqual(session.state.feedback, .selectionTooLong)
                let generation = session.state.generation
                let changed = String(original.prefix(index)) + "ب" + String(original.dropFirst(index + 1))
                host.selectedText = changed

                session.perform(staleAction, token: held)
                XCTAssertNotEqual(session.state.generation, generation)
                XCTAssertEqual(host.selectedText, changed)
                XCTAssertTrue(host.writes.isEmpty)
                XCTAssertTrue(session.state.candidates.isEmpty)

                session.perform(.text("ج"), token: session.beginInput())
                XCTAssertEqual(host.writes, [.insertion("ج")])
                XCTAssertNil(host.selectedText)
            }
        }
    }

    @MainActor
    func testMiddleChangeAtWritePreflightCannotDeleteOversizedSelection() async {
        let firstHalf = String(repeating: "ت", count: 512)
        let lastHalf = String(repeating: "ك", count: 512)
        let host = InputFakeDocument(selectedText: firstHalf + "ب" + lastHalf)
        let session = makeSession(host)
        let held = session.beginInput()
        let writeRead = host.readCount + 2
        let changed = firstHalf + "ج" + lastHalf
        host.onRead = { [weak host] in
            if host?.readCount == writeRead { host?.selectedText = changed }
        }

        session.perform(.backspace, token: held)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(host.selectedText, changed)
    }

    @MainActor
    func testOversizedSelectionWithoutBoundedIdentityCannotBeDeletedOrReplaced() async {
        let original = String(repeating: "ت", count: 40_000)
        let host = InputFakeDocument(selectedText: original)
        let session = makeSession(host)
        XCTAssertEqual(session.refresh().feedback, .selectionTooLong)
        session.perform(.backspace, token: session.beginInput())
        session.perform(.text("ب"), token: session.beginInput())
        session.perform(.backspace)
        XCTAssertTrue(host.writes.isEmpty)
        XCTAssertEqual(host.selectedText, original)
    }

    @MainActor
    func testFieldRestrictionIsAnnouncedOncePerFieldOrCompositionModeTransition() async throws {
        let host = InputFakeDocument()
        host.traits.restrictedKeyboard = true
        let session = makeSession(host)
        XCTAssertNil(session.refresh().feedback)
        XCTAssertEqual(session.perform(.selectMode(.full)).feedback, .fieldRestricted)
        let fullEvent = try XCTUnwrap(session.state.fieldRestrictionEvent)
        XCTAssertEqual(session.refresh().fieldRestrictionEvent, fullEvent)
        XCTAssertNil(session.perform(.selectMode(.full)).feedback)
        XCTAssertNil(session.perform(.text("ك")).feedback)
        XCTAssertNil(session.state.fieldRestrictionEvent)
        XCTAssertNil(session.perform(.text("ت")).feedback)
        host.selectedText = "كت"
        host.before = ""
        XCTAssertNil(session.proxyDidChange().feedback)
        XCTAssertTrue(session.state.candidates.isEmpty)
        XCTAssertEqual(session.perform(.selectMode(.internalOnly)).feedback, .fieldRestricted)
        let internalEvent = try XCTUnwrap(session.state.fieldRestrictionEvent)
        XCTAssertNotEqual(internalEvent, fullEvent)
        XCTAssertNil(session.perform(.text("ب")).feedback)

        host.documentID = UUID()
        host.before = ""
        XCTAssertEqual(session.proxyDidChange().feedback, .fieldRestricted)
        let newFieldEvent = try XCTUnwrap(session.state.fieldRestrictionEvent)
        XCTAssertNotEqual(newFieldEvent, internalEvent)
        XCTAssertNil(session.perform(.text("ب")).feedback)
        XCTAssertNil(session.perform(.selectMode(.literal)).feedback)
        XCTAssertEqual(session.perform(.selectMode(.internalOnly)).feedback, .fieldRestricted)

        host.documentID = UUID()
        host.traits.restrictedKeyboard = false
        host.before = nil
        host.after = nil
        host.hasTextOverride = true
        XCTAssertNil(session.proxyDidChange().feedback)
        XCTAssertEqual(session.perform(.text("ت")).feedback, .contextUnavailable)
        XCTAssertEqual(host.writes, [.insertion("ك"), .insertion("ت"), .insertion("ب"), .insertion("ب"), .insertion("ت")])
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
    var beforeCharacterLimit: Int?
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
        let visibleBefore = beforeCharacterLimit.flatMap { limit in before.map { String($0.suffix(limit)) } } ?? before
        return KeyboardDocumentSnapshot(
            documentID: documentID,
            hasText: hasTextOverride ?? hasText,
            before: visibleBefore,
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
