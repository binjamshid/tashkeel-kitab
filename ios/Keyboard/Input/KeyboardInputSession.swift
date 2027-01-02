import Foundation

enum KeyboardInputAction {
    case text(String)
    case mark(String)
    case space
    case backspace
    case returnKey
    case move(Int)
    case scrub(offset: Int, finishingPendingRevision: UInt64?)
    case selectMode(VowelMode)
    case chooseCandidate(mode: VowelMode, revision: UInt64, variant: KeyboardCandidateVariant? = nil)
    case finishComposition
    case cancel

    fileprivate var canUseNewAnchorAfterPendingCancellation: Bool {
        switch self {
        case let .text(text):
            guard let scalar = KeyboardArabicEditing.singleScalar(in: text) else { return false }
            return KeyboardArabicEditing.isBase(scalar)
        case .selectMode, .cancel:
            return true
        default:
            return false
        }
    }
}

enum KeyboardInputFeedback: Equatable {
    case contextUnavailable
    case fieldRestricted
    case markUnavailable
    case invalidMark
    case selectionTooLong
    case predictionUnavailable
    case invalidPrediction
    case finishPendingWord
    case compositionCancelled
    case documentChanged
}

struct KeyboardInputToken {
    fileprivate let documentID: UUID?
    fileprivate let generation: UInt64
    fileprivate let returnGeneration: UInt64
    fileprivate let sequence: UInt64
    fileprivate let pendingPreview: KeyboardPendingPreview?
    fileprivate let cancelledPendingAtCapture: Bool
}

fileprivate struct KeyboardPendingPreview {
    let editRevision: UInt64
    let presentationRevision: UInt64
    let text: String
}

enum KeyboardCandidateVariant: Equatable {
    case completion
    case reading(Int)
}

struct KeyboardInputCandidate {
    let mode: VowelMode
    let text: String
    var variant: KeyboardCandidateVariant? = nil

    var isReading: Bool {
        if case .some(.reading(_)) = variant { return true }
        return false
    }
}

struct KeyboardInputState {
    let mode: VowelMode
    let pendingRawText: String?
    let pendingText: String?
    let candidates: [KeyboardInputCandidate]
    let revision: UInt64
    let generation: UInt64
    let hasSelection: Bool
    let isReturnEnabled: Bool
    let feedback: KeyboardInputFeedback?
    // Multiple renders of the same notice must not repeat its announcement.
    let fieldRestrictionEvent: UInt64?

    var hasPendingWord: Bool { pendingRawText != nil }
}

@MainActor
final class KeyboardInputSession {
    private let proxy: any KeyboardDocumentProxy
    private let predictionAvailable: () -> Bool
    private let predict: (String) -> VocalizedForms?

    private var observed: KeyboardDocumentSnapshot?
    private var pending: KeyboardPendingWord?
    private var candidates: [KeyboardInputCandidate] = []
    private var awaitingInsert: InsertEcho?
    private var literalContinuation = false
    private var revision: UInt64 = 0
    private var pendingEditRevision: UInt64 = 0
    private var inputSequence: UInt64 = 0
    private var completedScrubSequence: UInt64?
    private var generation: UInt64 = 0
    private var returnGeneration: UInt64 = 0
    private var mode: VowelMode = .literal
    private var feedback: KeyboardInputFeedback?
    private var announcedRestriction: RestrictionNotice?
    private var restrictionEventSequence: UInt64 = 0
    private var isActive = true
    private var isHandlingInput = false

    private(set) var isPerformingProxyOperation = false
    private var receivedProxyCallback = false
    private var awaitingDragCallback = false

    init(
        proxy: any KeyboardDocumentProxy,
        predictionAvailable: @escaping () -> Bool = { true },
        predict: @escaping (String) -> VocalizedForms?
    ) {
        self.proxy = proxy
        self.predictionAvailable = predictionAvailable
        self.predict = predict
    }

    var state: KeyboardInputState {
        let raw = pending?.raw
        return KeyboardInputState(
            mode: mode,
            pendingRawText: raw,
            pendingText: raw.map { candidates.first?.text ?? $0 },
            candidates: candidates,
            revision: revision,
            generation: generation,
            hasSelection: observed?.selection.exists ?? false,
            isReturnEnabled: raw != nil || hostAllowsReturn,
            feedback: feedback,
            fieldRestrictionEvent: feedback == .fieldRestricted ? restrictionEventSequence : nil
        )
    }

    @discardableResult
    func activate() -> KeyboardInputState {
        guard !isHandlingInput else { return state }
        isActive = true
        return refresh()
    }

    func deactivate() {
        isActive = false
        invalidate(feedback: nil)
    }

    @discardableResult
    func refresh() -> KeyboardInputState {
        guard isActive, !isHandlingInput else { return state }
        isHandlingInput = true
        defer { isHandlingInput = false }
        _ = observeLatest()
        return stateWithRestrictionFeedback()
    }

    @discardableResult
    func externalChange() -> KeyboardInputState {
        guard isActive else { return state }
        invalidate(feedback: pending == nil ? nil : .compositionCancelled)
        return refresh()
    }

    @discardableResult
    func proxyDidChange(duringCursorDrag: Bool = false) -> KeyboardInputState {
        guard isActive else { return state }
        if isPerformingProxyOperation {
            receivedProxyCallback = true
            return state
        }
        if isHandlingInput { return externalChange() }
        isHandlingInput = true
        defer { isHandlingInput = false }
        // UIKit can acknowledge a verified cursor step asynchronously. Accept one
        // matching echo only while the originating exclusive gesture is still held.
        let expectEcho = duringCursorDrag && awaitingDragCallback
        awaitingDragCallback = false
        if expectEcho, let prior = observed, !prior.selection.exists {
            let current = proxy.read()
            guard isActive else { return state }
            if prior.matches(current) { return state }
            reconcile(current, knownChange: true)
        } else {
            _ = observeLatest(knownChange: true)
        }
        return stateWithRestrictionFeedback()
    }

    @discardableResult
    func refreshPrediction() -> KeyboardInputState {
        guard isActive, !isHandlingInput else { return state }
        isHandlingInput = true
        defer { isHandlingInput = false }
        let previousRevision = revision
        guard observeLatest() else { return state }
        if previousRevision == revision {
            feedback = nil
            updateCandidates()
        }
        return stateWithRestrictionFeedback()
    }

    // Capture before queuing a tap, alternate, repeat or scrub. Carry the same token
    // through release. Candidate buttons also carry the revision shown at capture.
    func beginInput() -> KeyboardInputToken? {
        guard isActive, !isHandlingInput else { return nil }
        let hadPending = pending != nil
        let capturedGeneration = generation
        refresh()
        guard let observed else { return nil }
        inputSequence &+= 1
        awaitingDragCallback = false
        return KeyboardInputToken(
            documentID: observed.documentID,
            generation: generation,
            returnGeneration: returnGeneration,
            sequence: inputSequence,
            pendingPreview: pendingText.map {
                KeyboardPendingPreview(editRevision: pendingEditRevision, presentationRevision: revision, text: $0)
            },
            cancelledPendingAtCapture: hadPending && capturedGeneration != generation && pending == nil
        )
    }

    // This overload is for a new synchronous activation, such as VoiceOver.
    @discardableResult
    func perform(_ action: KeyboardInputAction) -> KeyboardInputState {
        perform(action, capturedToken: nil)
    }

    @discardableResult
    func perform(_ action: KeyboardInputAction, token: KeyboardInputToken?) -> KeyboardInputState {
        guard let token else { return state }
        return perform(action, capturedToken: token)
    }

    private func perform(_ action: KeyboardInputAction, capturedToken token: KeyboardInputToken?) -> KeyboardInputState {
        guard isActive, !isHandlingInput,
              token == nil || token?.generation == generation else { return state }
        isHandlingInput = true
        defer { isHandlingInput = false }

        let hadPending = pending != nil
        guard observeLatest(), let observed else { return state }
        if let token {
            guard token.generation == generation, token.documentID == observed.documentID else {
                return stateWithRestrictionFeedback()
            }
        }
        let cancelledPending = token?.cancelledPendingAtCapture ?? (hadPending && pending == nil)
        guard !cancelledPending || action.canUseNewAnchorAfterPendingCancellation else {
            return stateWithRestrictionFeedback()
        }
        feedback = nil

        switch action {
        case let .scrub(offset, finishingRevision):
            scrub(offset: offset, finishingPendingRevision: finishingRevision, token: token)
        case let .text(text):
            insertPrintable(text, on: observed, preview: token?.pendingPreview)
        case let .mark(mark):
            applyMark(mark, on: observed)
        case .space:
            insertPrintable(" ", on: observed, preview: token?.pendingPreview)
        case .backspace:
            backspace()
        case .returnKey:
            guard token == nil || token?.returnGeneration == returnGeneration else { break }
            if let text = pendingText {
                write(.insert(text))
            } else if hostAllowsReturn {
                write(.insert("\n"))
            }
        case let .move(offset):
            if pending != nil {
                feedback = .finishPendingWord
            } else if awaitingInsert != nil {
                feedback = .documentChanged
            } else if offset != 0 {
                write(.move(offset))
            }
        case let .selectMode(newMode):
            selectMode(newMode)
        case let .chooseCandidate(candidateMode, candidateRevision, variant):
            guard candidateRevision == revision,
                  let choice = candidates.first(where: { $0.mode == candidateMode && $0.variant == variant })
            else { break }
            if observed.selection.exists { returnGeneration &+= 1 }
            if case let .text(original) = observed.selection, keyboardTextEquals(choice.text, original) {
                // Keeping the original selection must not trigger host replacement or formatting loss.
                clearPresentation()
            } else {
                write(.insert(choice.text))
            }
        case .finishComposition:
            if let pending { write(.insert(pending.raw)) }
        case .cancel:
            invalidate(feedback: nil)
            self.observed = observed
        }
        return stateWithRestrictionFeedback()
    }

    private struct RestrictionNotice: Equatable {
        let documentID: UUID?
        let mode: VowelMode
    }

    private func stateWithRestrictionFeedback() -> KeyboardInputState {
        if let observed, !observed.traits.allowsComposition, mode != .literal {
            let restriction = RestrictionNotice(documentID: observed.documentID, mode: mode)
            if restriction != announcedRestriction {
                announcedRestriction = restriction
                restrictionEventSequence &+= 1
                feedback = .fieldRestricted
            }
        } else {
            announcedRestriction = nil
        }
        return state
    }

    private var pendingText: String? {
        guard let pending else { return nil }
        return candidates.first?.text ?? pending.raw
    }

    private var hostAllowsReturn: Bool {
        guard let observed else { return false }
        return !observed.traits.enablesReturnKeyAutomatically || observed.hasText
    }

    private func invalidate(feedback: KeyboardInputFeedback?) {
        generation &+= 1
        observed = nil
        awaitingInsert = nil
        literalContinuation = false
        awaitingDragCallback = false
        completedScrubSequence = nil
        clearPresentation()
        self.feedback = feedback
    }

    private func clearPresentation() {
        // A touch captured while confirming a word cannot become a host Return.
        if pending != nil {
            returnGeneration &+= 1
            pendingEditRevision &+= 1
        }
        pending = nil
        candidates.removeAll()
        revision &+= 1
    }

    @discardableResult
    private func observeLatest(knownChange: Bool = false) -> Bool {
        let readGeneration = generation
        let live = proxy.read()
        guard isActive, generation == readGeneration else { return false }
        reconcile(live, knownChange: knownChange)
        return isActive && observed != nil
    }

    private func reconcile(_ live: KeyboardDocumentSnapshot, knownChange: Bool = false) {
        guard let previous = observed else {
            observed = live
            updateCandidates()
            return
        }
        let unchanged = previous.matches(live)
        if unchanged && !knownChange { return }

        if !unchanged, awaitingInsert?.outcome(in: live) == .observed {
            awaitingInsert = nil
        } else {
            invalidate(feedback: pending == nil ? nil : .compositionCancelled)
        }
        observed = live
        updateCandidates()
    }

    private func insertPrintable(
        _ text: String, on snapshot: KeyboardDocumentSnapshot, preview: KeyboardPendingPreview?
    ) {
        guard let first = text.unicodeScalars.first, let last = text.unicodeScalars.last else { return }
        let scalar = KeyboardArabicEditing.singleScalar(in: text)
        if let scalar, KeyboardArabicEditing.isMark(scalar) {
            applyMark(text, on: snapshot)
            return
        }

        if let scalar, KeyboardArabicEditing.isBase(scalar) {
            if var word = pending {
                word.append(scalar)
                save(word)
                return
            }
            if mode != .literal, snapshot.traits.allowsComposition,
               !literalContinuation, !snapshot.selection.exists {
                if canStartWord(in: snapshot) {
                    var word = KeyboardPendingWord()
                    word.append(scalar)
                    save(word)
                    return
                }
                feedback = .contextUnavailable
            }
        }

        let endsAtBoundary = KeyboardArabicEditing.isWordBoundary(last)
        let extendsPendingBase = first == KeyboardArabicEditing.tatweel
            || KeyboardArabicEditing.canAttachToPrevious(first)
        if let pending {
            let word: String
            if extendsPendingBase {
                word = pending.raw
            } else if let preview, preview.editRevision == pendingEditRevision {
                word = preview.text
            } else {
                // Touches queued ahead of this delimiter may have edited the word.
                word = pendingText ?? pending.raw
            }
            write(.insert(word + text), keepLiteralContinuation: !endsAtBoundary)
        } else {
            let keepLiteral = (literalContinuation || first == KeyboardArabicEditing.tatweel)
                && !endsAtBoundary
            write(.insert(text), keepLiteralContinuation: keepLiteral)
        }
    }

    private func canStartWord(in snapshot: KeyboardDocumentSnapshot) -> Bool {
        guard snapshot.documentID != nil, awaitingInsert == nil else { return false }

        if !snapshot.hasText {
            return (snapshot.before?.isEmpty ?? true) && (snapshot.after?.isEmpty ?? true)
                && !snapshot.beforeWasTruncated && !snapshot.afterWasTruncated
        }

        if let before = snapshot.before?.unicodeScalars.last {
            return KeyboardArabicEditing.isWordBoundary(before) && hasRightBoundary(snapshot)
        }
        if snapshot.before?.isEmpty == true, !snapshot.beforeWasTruncated,
           let after = snapshot.after?.unicodeScalars.first {
            return KeyboardArabicEditing.isWordBoundary(after)
        }
        return false
    }

    private func hasRightBoundary(_ snapshot: KeyboardDocumentSnapshot) -> Bool {
        if let first = snapshot.after?.unicodeScalars.first {
            return KeyboardArabicEditing.isWordBoundary(first)
        }
        return !snapshot.afterWasTruncated
    }

    private func applyMark(_ text: String, on snapshot: KeyboardDocumentSnapshot) {
        guard let mark = KeyboardArabicEditing.singleScalar(in: text),
              KeyboardArabicEditing.isMark(mark) else {
            feedback = .invalidMark
            return
        }

        if var word = pending {
            guard word.applyMark(mark) else {
                feedback = .invalidMark
                return
            }
            save(word)
        } else {
            guard snapshot.documentID != nil, snapshot.hasText, !snapshot.selection.exists,
                  awaitingInsert == nil, hasRightBoundary(snapshot),
                  let previous = snapshot.before?.last,
                  let letters = KeyboardArabicEditing.letters(in: String(previous)),
                  letters.count == 1, let letter = letters.first,
                  letter.marks.count < 3, KeyboardArabicEditing.validInferredMarks(letter.marks),
                  KeyboardArabicEditing.applying(mark, to: letter.marks) == letter.marks + [mark] else {
                feedback = .markUnavailable
                return
            }
            write(.insert(text), keepLiteralContinuation: literalContinuation)
        }
    }

    private func save(_ word: KeyboardPendingWord) {
        if word.fits {
            pendingEditRevision &+= 1
            completedScrubSequence = nil
            pending = word
            updateCandidates()
        } else {
            write(.insert(word.raw), keepLiteralContinuation: true)
        }
    }

    private func backspace() {
        if var word = pending {
            word.undo()
            if word.isEmpty {
                clearPresentation()
            } else {
                save(word)
            }
        } else {
            write(.delete, keepLiteralContinuation: literalContinuation)
        }
    }

    private func selectMode(_ newMode: VowelMode) {
        guard mode != newMode else { return }
        mode = newMode
        if newMode == .literal, let pending {
            write(.insert(pending.raw))
        } else {
            pendingEditRevision &+= 1
            updateCandidates()
        }
    }

    private func updateCandidates() {
        revision &+= 1
        candidates.removeAll()
        guard let observed else { return }

        let candidateGeneration = generation
        let candidateRevision = revision
        if let pending {
            let raw = pending.raw
            let forms = predictForms(raw, pending: pending, in: observed)
            guard generation == candidateGeneration, revision == candidateRevision else { return }
            if let forms {
                setCandidates(forms, preferred: mode)
            } else {
                candidates = [KeyboardInputCandidate(mode: .literal, text: raw)]
            }
            return
        }

        switch observed.selection {
        case .none:
            break
        case .tooLong:
            feedback = .selectionTooLong
        case let .text(raw):
            guard observed.traits.allowsComposition else { return }
            guard observed.documentID != nil, observed.hasText,
                  awaitingInsert == nil,
                  KeyboardArabicEditing.completeSelection(raw, in: observed) else {
                feedback = .contextUnavailable
                return
            }
            let forms = predictForms(raw, pending: nil, in: observed)
            guard generation == candidateGeneration, revision == candidateRevision else { return }
            if let forms {
                setCandidates(forms, preferred: mode == .literal ? .full : mode)
                if candidates.allSatisfy({ keyboardTextEquals($0.text, raw) }) { candidates.removeAll() }
            }
        }
    }

    private func setCandidates(_ forms: VocalizedForms, preferred: VowelMode) {
        for option in [preferred] + VowelMode.allCases.filter({ $0 != preferred }) {
            let text = forms.text(for: option)
            if option != .literal, keyboardTextEquals(text, forms.raw),
               pending == nil || option != preferred {
                // Only a pending word needs a preferred preview identical to the
                // original. A selection with no change always means "keep original".
                continue
            }
            if !candidates.contains(where: { keyboardTextEquals($0.text, text) }) {
                candidates.append(KeyboardInputCandidate(mode: option, text: text))
            }
        }
        if pending == nil {
            // Match the editor's fill-only action by leaving marked letters intact.
            let completion = String(zip(forms.raw, forms.full).map { original, predicted in
                original.unicodeScalars.count > 1 ? original : predicted
            })
            if !candidates.contains(where: { keyboardTextEquals($0.text, completion) }) {
                candidates.append(KeyboardInputCandidate(mode: .full, text: completion, variant: .completion))
            }
        }
        for (index, text) in forms.alternatives.enumerated() {
            guard !keyboardTextEquals(text, forms.raw),
                  !candidates.contains(where: { keyboardTextEquals($0.text, text) }) else { continue }
            candidates.append(KeyboardInputCandidate(mode: .full, text: text, variant: .reading(index)))
        }
    }

    private func predictForms(
        _ raw: String, pending: KeyboardPendingWord?, in snapshot: KeyboardDocumentSnapshot
    ) -> VocalizedForms? {
        let context = KeyboardArabicEditing.precedingWords(in: snapshot).map { $0 + " " }.joined()
        let request = context + raw
        guard let forms = checkedPrediction(request) else { return nil }

        func applyLocks(_ text: String) -> String? {
            guard let pending else { return text }
            guard let letters = KeyboardArabicEditing.letters(in: text) else { return nil }
            return pending.overlay(on: letters)
        }

        func activeForm(_ form: String) -> String? {
            // Validation guarantees one grapheme per original grapheme, including
            // separators. Discard every contextual prediction before presenting it.
            guard KeyboardArabicEditing.validSelectionForm(form, source: request) else { return nil }
            return applyLocks(String(form.dropFirst(context.count)))
        }

        guard let full = activeForm(forms.full), let internalOnly = activeForm(forms.internalOnly),
              let endings = activeForm(forms.endings) else {
            feedback = .invalidPrediction
            return nil
        }

        // Bound work and memory even if a provider offers an excessive number of readings.
        let alternatives = forms.alternatives.prefix(8).compactMap { alternative -> String? in
            guard let candidate = KeyboardArabicEditing.replacingLastWord(
                in: full, source: raw, with: alternative
            ) else { return nil }
            return applyLocks(candidate)
        }
        return VocalizedForms(raw: raw, full: full, internalOnly: internalOnly,
                              endings: endings, alternatives: alternatives)
    }

    private func checkedPrediction(_ raw: String) -> VocalizedForms? {
        let predictionGeneration = generation
        let available = predictionAvailable()
        guard isActive, generation == predictionGeneration else { return nil }
        guard available else {
            feedback = .predictionUnavailable
            return nil
        }
        guard let forms = predict(raw) else {
            if isActive, generation == predictionGeneration { feedback = .invalidPrediction }
            return nil
        }
        guard isActive, generation == predictionGeneration else { return nil }
        guard keyboardTextEquals(forms.raw, raw) else {
            feedback = .invalidPrediction
            return nil
        }
        return forms
    }

    private enum Write {
        case insert(String)
        case delete
        case move(Int)
    }

    private enum WriteOutcome: Equatable {
        case observed
        case unconfirmed
        case invalidated
    }

    private func scrub(offset: Int, finishingPendingRevision: UInt64?, token: KeyboardInputToken?) {
        guard offset != 0 else { return }
        guard observed?.documentID != nil else {
            feedback = .contextUnavailable
            return
        }
        guard awaitingInsert == nil else {
            feedback = .documentChanged
            return
        }
        if let finishingPendingRevision {
            guard let pending else { return }
            if let token {
                guard let preview = token.pendingPreview,
                      preview.presentationRevision == finishingPendingRevision,
                      preview.editRevision == pendingEditRevision else {
                    feedback = .finishPendingWord
                    return
                }
            } else if finishingPendingRevision != revision {
                return
            }
            switch write(.insert(pending.raw), requiresCompleteInsertEcho: true) {
            case .observed:
                completedScrubSequence = token?.sequence
            case .unconfirmed:
                generation &+= 1
                feedback = .documentChanged
                return
            case .invalidated:
                return
            }
        } else {
            guard pending == nil else {
                feedback = .finishPendingWord
                return
            }
            if let token, token.pendingPreview != nil, token.sequence != completedScrubSequence {
                return
            }
        }
        let start = observed
        let outcome = write(.move(offset))
        if outcome == .observed, !receivedProxyCallback, let start, let observed,
           !start.matches(observed), !observed.selection.exists {
            awaitingDragCallback = true
        }
    }

    @discardableResult
    private func write(
        _ operation: Write, keepLiteralContinuation: Bool = false, requiresCompleteInsertEcho: Bool = false
    ) -> WriteOutcome {
        guard let anchor = observed else { return .invalidated }
        let writeGeneration = generation
        let live = proxy.read()
        guard isActive, generation == writeGeneration else { return .invalidated }
        guard anchor.matches(live) else {
            reconcile(live)
            return .invalidated
        }

        // A delivery attempt consumes the preview even if the host ignores it.
        clearPresentation()
        literalContinuation = keepLiteralContinuation
        awaitingInsert = nil
        var echo: InsertEcho?
        receivedProxyCallback = false
        awaitingDragCallback = false
        isPerformingProxyOperation = true
        switch operation {
        case let .insert(text):
            completedScrubSequence = nil
            echo = InsertEcho(anchor: anchor, text: text)
            proxy.insertText(text)
        case .delete:
            completedScrubSequence = nil
            proxy.deleteBackward()
        case let .move(offset):
            proxy.adjustTextPosition(byCharacterOffset: offset)
        }
        isPerformingProxyOperation = false

        guard isActive else { return .invalidated }
        let readGeneration = generation
        let reply = proxy.read()
        guard isActive, generation == readGeneration else { return .invalidated }
        if generation != writeGeneration {
            reconcile(reply)
            return .invalidated
        }

        let replyIsUnchanged = anchor.matches(reply)
        let outcome: WriteOutcome
        if let echo {
            outcome = replyIsUnchanged
                ? .unconfirmed
                : echo.outcome(in: reply, requiresCompleteText: requiresCompleteInsertEcho)
            if outcome == .unconfirmed {
                awaitingInsert = echo
            }
        } else {
            let matchesEdit = anchor.documentID == reply.documentID && anchor.traits == reply.traits
                && (!replyIsUnchanged || !receivedProxyCallback)
                && matchesDeleteOrMove(operation, from: anchor, to: reply)
            outcome = matchesEdit ? .observed : .invalidated
        }
        if outcome == .invalidated {
            invalidate(feedback: .documentChanged)
        }
        observed = reply
        if !replyIsUnchanged { updateCandidates() }
        if outcome == .invalidated { feedback = .documentChanged }
        return outcome
    }

    private func matchesDeleteOrMove(
        _ operation: Write, from anchor: KeyboardDocumentSnapshot, to reply: KeyboardDocumentSnapshot
    ) -> Bool {
        guard !reply.selection.exists else { return false }
        switch operation {
        case .insert:
            return false
        case .delete:
            guard keyboardTextEquals(anchor.after, reply.after),
                  anchor.afterWasTruncated == reply.afterWasTruncated else { return false }
            let replyHasVisibleText = reply.before?.isEmpty == false || reply.after?.isEmpty == false
            guard reply.hasText == replyHasVisibleText else { return false }
            if anchor.selection.exists {
                return keyboardTextEquals(anchor.before, reply.before)
                    && anchor.beforeWasTruncated == reply.beforeWasTruncated
            }
            guard let before = anchor.before else { return !anchor.hasText && anchor.matches(reply) }
            // A UIKit field can remove the trailing haraka separately from its base.
            // Accept only that exact scalar edit or the complete grapheme deletion.
            if let final = before.unicodeScalars.last, KeyboardArabicEditing.isMark(final),
               let cluster = before.last, KeyboardArabicEditing.letters(in: String(cluster))?.count == 1 {
                let withoutMark = String(before.unicodeScalars.dropLast())
                if Self.matchesResizedContext(
                    reply.before, expected: withoutMark, previous: before,
                    fromEnd: true, growing: false, wasTruncated: anchor.beforeWasTruncated
                ) { return true }
            }
            return Self.matchesResizedContext(
                reply.before, expected: String(before.dropLast()), previous: before,
                fromEnd: true, growing: false, wasTruncated: anchor.beforeWasTruncated
            )
        case let .move(offset):
            guard !anchor.selection.exists, anchor.hasText == reply.hasText else { return false }
            let before = anchor.before ?? ""
            let after = anchor.after ?? ""
            let towardStart = offset < 0
            let source = towardStart ? before : after
            let count = Int(min(offset.magnitude, UInt(source.count)))
            if count == 0 {
                // A missing edge alone cannot establish that a requested step was a no-op.
                let edge = towardStart ? anchor.before : anchor.after
                return (edge != nil || !anchor.hasText) && anchor.matches(reply)
            }
            let left = towardStart ? String(before.dropLast(count)) : before + String(after.prefix(count))
            let right = towardStart ? String(before.suffix(count)) + after : String(after.dropFirst(count))
            return Self.matchesResizedContext(
                reply.before, expected: left, previous: before, fromEnd: true,
                growing: !towardStart, wasTruncated: anchor.beforeWasTruncated
            ) && Self.matchesResizedContext(
                reply.after, expected: right, previous: after, fromEnd: false,
                growing: towardStart, wasTruncated: anchor.afterWasTruncated
            )
        }
    }

    private static func matchesResizedContext(
        _ reply: String?, expected: String, previous: String, fromEnd: Bool, growing: Bool, wasTruncated: Bool
    ) -> Bool {
        guard let reply else { return expected.isEmpty && !wasTruncated }
        let projected = KeyboardContextWindow(expected, fromEnd: fromEnd).text
        if keyboardTextEquals(projected, reply) { return !reply.isEmpty || !wasTruncated }
        guard wasTruncated || sameWindowSize(previous, reply) else { return false }
        let shorter = growing ? reply : projected
        let longer = growing ? expected : reply
        return !shorter.isEmpty && matchesEdge(shorter, in: longer, fromEnd: fromEnd)
    }

    nonisolated private static func sameWindowSize(_ previous: String, _ current: String) -> Bool {
        previous.count == current.count || previous.utf16.count == current.utf16.count
    }

    nonisolated private static func matchesEdge(_ edge: String, in text: String, fromEnd: Bool) -> Bool {
        let count = edge.utf8.count
        return fromEnd
            ? text.utf8.suffix(count).elementsEqual(edge.utf8)
            : text.utf8.prefix(count).elementsEqual(edge.utf8)
    }

    private struct InsertEcho {
        let anchor: KeyboardDocumentSnapshot
        let text: String

        func outcome(in current: KeyboardDocumentSnapshot, requiresCompleteText: Bool = false) -> WriteOutcome {
            guard anchor.documentID == current.documentID, anchor.traits == current.traits,
                  !current.selection.exists, current.hasText,
                  anchor.afterWasTruncated == current.afterWasTruncated,
                  keyboardTextEquals(anchor.after, current.after) else { return .invalidated }
            guard let currentBefore = current.before, !currentBefore.isEmpty,
                  let before = anchor.before ?? (anchor.hasText ? nil : "") else { return .unconfirmed }
            let expected = before + text
            let projected = KeyboardContextWindow(expected, fromEnd: true).text
            if keyboardTextEquals(currentBefore, projected) {
                if requiresCompleteText && !KeyboardInputSession.matchesEdge(text, in: currentBefore, fromEnd: true) {
                    return .unconfirmed
                }
                return .observed
            }
            guard currentBefore.utf8.count < expected.utf8.count,
                  KeyboardInputSession.matchesEdge(currentBefore, in: expected, fromEnd: true) else {
                return .invalidated
            }

            // A shorter rolling window must show the insertion and unchanged context.
            let overlap = String(decoding: currentBefore.utf8.dropLast(text.utf8.count), as: UTF8.self)
            guard !overlap.isEmpty,
                  anchor.beforeWasTruncated || current.beforeWasTruncated
                    || KeyboardInputSession.sameWindowSize(before, currentBefore)
            else { return .unconfirmed }
            return .observed
        }
    }
}
