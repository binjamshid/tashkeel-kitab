import Foundation

enum KeyboardInputAction {
    case text(String)
    case mark(String)
    case space
    case backspace
    case returnKey
    case move(Int)
    case selectMode(VowelMode)
    case chooseCandidate(mode: VowelMode, revision: UInt64)
    case finishComposition
    case cancel
}

enum KeyboardInputFeedback: Equatable {
    case contextUnavailable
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
}

struct KeyboardInputCandidate {
    let mode: VowelMode
    let text: String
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
    private var generation: UInt64 = 0
    private var returnGeneration: UInt64 = 0
    private var mode: VowelMode = .literal
    private var feedback: KeyboardInputFeedback?
    private var isActive = true
    private var isHandlingInput = false

    // Callbacks caused by a synchronous proxy operation can use refresh().
    // Independently known document, text or selection changes use externalChange().
    private(set) var isPerformingProxyOperation = false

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
            feedback: feedback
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
        return state
    }

    @discardableResult
    func externalChange() -> KeyboardInputState {
        guard isActive else { return state }
        invalidate(feedback: pending == nil ? nil : .compositionCancelled)
        return refresh()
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
        return state
    }

    // Capture before queuing a tap, alternate, repeat or scrub. Carry the same token
    // through release. Candidate buttons also carry the revision shown at capture.
    func beginInput() -> KeyboardInputToken? {
        guard isActive, !isHandlingInput else { return nil }
        refresh()
        guard let observed else { return nil }
        return KeyboardInputToken(
            documentID: observed.documentID,
            generation: generation,
            returnGeneration: returnGeneration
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

        guard observeLatest(), let observed else { return state }
        if let token {
            guard token.generation == generation, token.documentID == observed.documentID else {
                return state
            }
        }
        feedback = nil

        switch action {
        case let .text(text):
            insertPrintable(text, on: observed)
        case let .mark(mark):
            applyMark(mark, on: observed)
        case .space:
            insertPrintable(" ", on: observed)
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
            } else if offset != 0 {
                write(.move(offset))
            }
        case let .selectMode(newMode):
            selectMode(newMode)
        case let .chooseCandidate(candidateMode, candidateRevision):
            guard candidateRevision == revision,
                  let choice = candidates.first(where: { $0.mode == candidateMode }) else {
                break
            }
            write(.insert(choice.text))
        case .finishComposition:
            if let pending { write(.insert(pending.raw)) }
        case .cancel:
            invalidate(feedback: nil)
            self.observed = observed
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
        clearPresentation()
        self.feedback = feedback
    }

    private func clearPresentation() {
        // A touch captured while confirming a word cannot become a host Return.
        if pending != nil { returnGeneration &+= 1 }
        pending = nil
        candidates.removeAll()
        revision &+= 1
    }

    @discardableResult
    private func observeLatest() -> Bool {
        let readGeneration = generation
        let live = proxy.read()
        guard isActive, generation == readGeneration else { return false }
        reconcile(live)
        return isActive && observed != nil
    }

    private func reconcile(_ live: KeyboardDocumentSnapshot) {
        guard let previous = observed else {
            observed = live
            updateCandidates()
            return
        }
        if previous.matches(live) { return }

        if awaitingInsert?.matches(live) == true {
            awaitingInsert = nil
        } else {
            invalidate(feedback: pending == nil ? nil : .compositionCancelled)
        }
        observed = live
        updateCandidates()
    }

    private func insertPrintable(_ text: String, on snapshot: KeyboardDocumentSnapshot) {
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
            if mode != .literal, !literalContinuation, !snapshot.selection.exists {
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
            let word = extendsPendingBase ? pending.raw : (pendingText ?? pending.raw)
            write(.insert(word + text), keepLiteralContinuation: !endsAtBoundary)
        } else {
            let keepLiteral = (literalContinuation || first == KeyboardArabicEditing.tatweel)
                && !endsAtBoundary
            write(.insert(text), keepLiteralContinuation: keepLiteral)
        }
    }

    private func canStartWord(in snapshot: KeyboardDocumentSnapshot) -> Bool {
        guard snapshot.documentID != nil, snapshot.traits.allowsComposition,
              awaitingInsert == nil, !snapshot.selection.exists else { return false }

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
                pending = word
                updateCandidates()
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
            let forms = predictWord(pending, in: observed)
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
            guard observed.documentID != nil, observed.hasText, observed.traits.allowsComposition,
                  awaitingInsert == nil,
                  KeyboardArabicEditing.completeSelection(raw, in: observed) else {
                feedback = .contextUnavailable
                return
            }
            let forms = predictSelection(raw)
            guard generation == candidateGeneration, revision == candidateRevision else { return }
            if let forms, !keyboardTextEquals(raw, forms.full) || !keyboardTextEquals(raw, forms.internalOnly) {
                setCandidates(forms, preferred: mode == .literal ? .full : mode)
            }
        }
    }

    private func setCandidates(_ forms: VocalizedForms, preferred: VowelMode) {
        for option in [preferred] + VowelMode.allCases.filter({ $0 != preferred }) {
            let text = forms.text(for: option)
            if option != preferred, option != .literal, keyboardTextEquals(text, forms.raw) {
                continue
            }
            if !candidates.contains(where: { keyboardTextEquals($0.text, text) }) {
                candidates.append(KeyboardInputCandidate(mode: option, text: text))
            }
        }
    }

    private func predictWord(_ word: KeyboardPendingWord, in snapshot: KeyboardDocumentSnapshot) -> VocalizedForms? {
        let precedingWords = KeyboardArabicEditing.precedingWords(in: snapshot)
        let raw = word.raw
        let request = (precedingWords + [raw]).joined(separator: " ")
        guard let forms = checkedPrediction(request) else { return nil }

        func activeForm(_ form: String) -> String? {
            let words = form.split(separator: " ", omittingEmptySubsequences: false)
            guard words.count == precedingWords.count + 1, let active = words.last else { return nil }
            for (original, predicted) in zip(precedingWords, words) {
                guard let units = KeyboardArabicEditing.letters(in: String(predicted)),
                      units.map(\.base).elementsEqual(original.unicodeScalars),
                      units.allSatisfy({ KeyboardArabicEditing.validInferredMarks($0.marks) }) else {
                    return nil
                }
            }
            guard let letters = KeyboardArabicEditing.letters(in: String(active)) else { return nil }
            return word.overlay(on: letters)
        }

        guard let full = activeForm(forms.full), let internalOnly = activeForm(forms.internalOnly) else {
            feedback = .invalidPrediction
            return nil
        }
        return VocalizedForms(raw: raw, full: full, internalOnly: internalOnly)
    }

    private func predictSelection(_ raw: String) -> VocalizedForms? {
        guard let forms = checkedPrediction(raw) else { return nil }
        guard KeyboardArabicEditing.validSelectionForm(forms.full, source: raw),
              KeyboardArabicEditing.validSelectionForm(forms.internalOnly, source: raw) else {
            feedback = .invalidPrediction
            return nil
        }
        return forms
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
        let limit = raw.utf16.count * 4
        guard keyboardTextEquals(forms.raw, raw),
              keyboardTextFits(forms.full, utf16Limit: limit),
              keyboardTextFits(forms.internalOnly, utf16Limit: limit) else {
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

    private func write(_ operation: Write, keepLiteralContinuation: Bool = false) {
        guard let anchor = observed else { return }
        let writeGeneration = generation
        let live = proxy.read()
        guard isActive, generation == writeGeneration else { return }
        guard anchor.matches(live) else {
            reconcile(live)
            return
        }

        // A delivery attempt consumes the preview even if the host ignores it.
        clearPresentation()
        literalContinuation = keepLiteralContinuation
        awaitingInsert = nil
        var echo: InsertEcho?
        isPerformingProxyOperation = true
        switch operation {
        case let .insert(text):
            echo = InsertEcho(anchor: anchor, text: text)
            proxy.insertText(text)
        case .delete:
            proxy.deleteBackward()
        case let .move(offset):
            proxy.adjustTextPosition(byCharacterOffset: offset)
        }
        isPerformingProxyOperation = false

        guard isActive else { return }
        let readGeneration = generation
        let reply = proxy.read()
        guard isActive, generation == readGeneration else { return }
        if generation != writeGeneration {
            reconcile(reply)
            return
        }

        if anchor.documentID != reply.documentID || anchor.traits != reply.traits {
            reconcile(reply)
            return
        }
        let replyIsUnchanged = anchor.matches(reply)
        if let echo {
            let matchesEcho = echo.matches(reply)
            if replyIsUnchanged || matchesEcho == nil {
                awaitingInsert = echo
            } else if matchesEcho == false {
                invalidate(feedback: .documentChanged)
            }
        }
        observed = reply
        if !replyIsUnchanged { updateCandidates() }
    }

    private struct InsertEcho {
        let anchor: KeyboardDocumentSnapshot
        let tail: String
        let expectedBefore: String?

        init(anchor: KeyboardDocumentSnapshot, text: String) {
            self.anchor = anchor
            let inserted = KeyboardContextWindow(text, fromEnd: true)
            tail = inserted.text
            if !inserted.truncated, !anchor.beforeWasTruncated, let before = anchor.before {
                expectedBefore = KeyboardContextWindow(before + text, fromEnd: true).text
            } else {
                expectedBefore = nil
            }
        }

        // nil represents an echo that the available context cannot establish.
        func matches(_ current: KeyboardDocumentSnapshot) -> Bool? {
            guard anchor.documentID == current.documentID, anchor.traits == current.traits,
                  !current.selection.exists, current.hasText else { return false }
            if let after = anchor.after, let currentAfter = current.after,
               !keyboardTextEquals(after, currentAfter) { return false }
            guard let before = current.before, !tail.isEmpty else { return nil }
            if let expectedBefore { return keyboardTextEquals(before, expectedBefore) }
            return before.utf8.suffix(tail.utf8.count).elementsEqual(tail.utf8)
        }
    }
}
