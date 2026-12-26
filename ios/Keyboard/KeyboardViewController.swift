import UIKit

/// One controller per loaded extension. Only this adapter talks to the host text field.
@MainActor
private final class UIKitDocument: KeyboardDocumentProxy {
    weak var controller: UIInputViewController?

    init(_ controller: UIInputViewController) {
        self.controller = controller
    }

    func read() -> KeyboardDocumentSnapshot {
        guard let proxy = controller?.textDocumentProxy else {
            return KeyboardDocumentSnapshot(documentID: nil, hasText: false, before: nil, after: nil)
        }
        let restricted: Bool
        switch proxy.keyboardType ?? .default {
        case .default, .twitter, .webSearch:
            restricted = false
        default:
            restricted = true
        }
        return KeyboardDocumentSnapshot(
            documentID: proxy.documentIdentifier,
            hasText: proxy.hasText,
            before: proxy.documentContextBeforeInput,
            after: proxy.documentContextAfterInput,
            selectedText: proxy.selectedText,
            traits: KeyboardInputTraits(
                autocorrectionDisabled: proxy.autocorrectionType == .no,
                restrictedKeyboard: restricted,
                enablesReturnKeyAutomatically: proxy.enablesReturnKeyAutomatically == true
            )
        )
    }

    func insertText(_ text: String) { controller?.textDocumentProxy.insertText(text) }
    func deleteBackward() { controller?.textDocumentProxy.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) {
        controller?.textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
    }
}

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let surface = KeyboardSurfaceView()
    private var engine: TashkeelEngine?
    private var loading: Task<Void, Never>?
    private var isAttached = false
    private var displayedGeneration: UInt64?
    private var displayedFeedback: KeyboardSurfaceFeedback?
    private var lastNeedsGlobe: Bool?
    private var isLandscape: Bool { traitCollection.verticalSizeClass == .compact }

    private lazy var session = KeyboardInputSession(
        proxy: UIKitDocument(self),
        predictionAvailable: { [weak self] in self?.engine != nil },
        predict: { [weak self] text in self?.engine?.forms(for: text) }
    )

    override func loadView() {
        inputView = surface
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        surface.systemGlobeButton.addTarget(
            self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents
        )
        surface.onAction = { [weak self] action in
            guard let self else { return }
            self.handle(action, token: self.session.beginInput())
        }
        surface.captureAction = { [weak self] in
            let token = self?.session.beginInput()
            return { [weak self] action in self?.handle(action, token: token) }
        }
        registerForTraitChanges([UITraitVerticalSizeClass.self]) { (controller: KeyboardViewController, _) in
            controller.renderIfAttached()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isAttached = true
        surface.resetLayer()
        render(session.activate())
        loadEngine()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        if isAttached, lastNeedsGlobe != needsInputModeSwitchKey { render(session.state) }
    }

    override func viewWillDisappear(_ animated: Bool) {
        isAttached = false
        session.deactivate()
        surface.cancelInteractions()
        surface.reportFeedback(nil)
        surface.update(snapshot: KeyboardSurfaceSnapshot(), traits: KeyboardSurfaceTraits())
        displayedFeedback = nil
        super.viewWillDisappear(animated)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        loading?.cancel()
        loading = nil
        engine = nil
        if isAttached {
            render(session.refreshPrediction())
        }
    }

    private func loadEngine() {
        guard engine == nil, loading == nil else { return }
        let url = Bundle.main.url(forResource: "TashkeelKitab", withExtension: "ttf")
        loading = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) {
                TashkeelEngine(fontURL: url)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.loading = nil
            self.engine = loaded
            if self.isAttached { self.render(self.session.refreshPrediction()) }
        }
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        observeFieldChange()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        observeFieldChange()
    }

    private func observeFieldChange() {
        guard isAttached, !session.isPerformingProxyOperation else { return }
        render(session.externalChange())
    }

    private func handle(_ action: KeyboardSurfaceAction, token: KeyboardInputToken?) {
        guard isAttached, let token else { return }
        if engine == nil { loadEngine() }
        let operation: KeyboardInputAction
        switch action {
        case .text(let value): operation = .text(value)
        case .mark(let value): operation = .mark(value)
        case .space: operation = .space
        case .delete: operation = .backspace
        case .returnKey:
            guard !session.state.hasPendingWord else { return }
            operation = .returnKey
        case .confirmPending(let revision):
            let state = session.state
            guard state.hasPendingWord, state.revision == revision else { return }
            operation = .returnKey
        case .selectMode(let mode): operation = .selectMode(mode)
        case let .acceptCandidate(mode, revision):
            operation = .chooseCandidate(mode: mode, revision: revision)
        case let .moveCursor(offset, revision):
            if let revision {
                guard session.state.hasPendingWord, session.state.revision == revision else { return }
                let finished = session.perform(.finishComposition, token: token)
                guard !finished.hasPendingWord else { render(finished); return }
            }
            operation = .move(offset)
        case .cancel: operation = .cancel
        }
        render(session.perform(operation, token: token))
    }

    private func renderIfAttached() {
        if isAttached { render(session.state) }
    }

    private func render(_ state: KeyboardInputState) {
        guard isAttached else { return }
        if displayedGeneration != state.generation {
            surface.cancelInteractions()
            displayedGeneration = state.generation
        }
        let proxy = textDocumentProxy
        switch proxy.keyboardAppearance ?? .default {
        case .dark: surface.overrideUserInterfaceStyle = .dark
        case .light: surface.overrideUserInterfaceStyle = .light
        default: surface.overrideUserInterfaceStyle = .unspecified
        }
        let needsGlobe = needsInputModeSwitchKey
        lastNeedsGlobe = needsGlobe
        surface.update(
            snapshot: KeyboardSurfaceSnapshot(
                mode: state.mode, revision: state.revision, hasPendingWord: state.hasPendingWord,
                candidates: state.candidates.map { KeyboardSurfaceCandidate(mode: $0.mode, text: $0.text) }
            ),
            traits: KeyboardSurfaceTraits(
                needsInputModeSwitchKey: needsGlobe, keyboardType: proxy.keyboardType ?? .default,
                returnKeyType: proxy.returnKeyType ?? .default, isReturnKeyEnabled: state.isReturnEnabled,
                isLandscape: isLandscape
            )
        )
        let feedback: KeyboardSurfaceFeedback?
        switch state.feedback {
        case .contextUnavailable: feedback = .contextUnavailable
        case .invalidMark, .markUnavailable: feedback = .markUnavailable
        case .invalidPrediction: feedback = .invalidPrediction
        case .predictionUnavailable: feedback = .engineUnavailable
        case .selectionTooLong: feedback = .inputTooLong
        case .documentChanged: feedback = .editNotApplied
        case .compositionCancelled, .finishPendingWord, nil: feedback = nil
        }
        if feedback != displayedFeedback {
            displayedFeedback = feedback
            surface.reportFeedback(feedback)
        }
    }
}
