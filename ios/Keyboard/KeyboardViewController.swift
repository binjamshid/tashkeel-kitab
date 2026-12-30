import UIKit

/// One controller per loaded extension. Only this adapter talks to the host text field.
@MainActor
private final class UIKitDocument: KeyboardDocumentProxy {
    weak var controller: UIInputViewController?
    private var lastReadID: UUID?

    init(_ controller: UIInputViewController) {
        self.controller = controller
    }

    func read() -> KeyboardDocumentSnapshot {
        guard let proxy = controller?.textDocumentProxy, let identifier = TKDocumentIdentifier(proxy) else {
            lastReadID = nil
            return KeyboardDocumentSnapshot(documentID: nil, hasText: false, before: nil, after: nil)
        }
        lastReadID = identifier
        let restricted: Bool
        switch proxy.keyboardType ?? .default {
        case .default, .twitter, .webSearch:
            restricted = false
        default:
            restricted = true
        }
        return KeyboardDocumentSnapshot(
            documentID: identifier,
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

    private var destination: (any UITextDocumentProxy)? {
        guard let lastReadID, let proxy = controller?.textDocumentProxy,
              TKDocumentIdentifier(proxy) == lastReadID else { return nil }
        return proxy
    }

    func insertText(_ text: String) { destination?.insertText(text) }
    func deleteBackward() { destination?.deleteBackward() }
    func adjustTextPosition(byCharacterOffset offset: Int) {
        destination?.adjustTextPosition(byCharacterOffset: offset)
    }
}

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let surface = KeyboardSurfaceView()
    private let loader = KeyboardEngineLoader(
        fontURL: Bundle.main.url(forResource: "TashkeelKitab", withExtension: "ttf")
    )
    private var isAttached = false
    private var displayedGeneration: UInt64?
    private var lastNeedsGlobe: Bool?
    private var lastFloatingPad: Bool?
    private var floatingPad: Bool {
        // iPadOS puts a globe in the system-owned floating frame under the extension.
        UIDevice.current.userInterfaceIdiom == .pad && view.bounds.width > 0 && view.bounds.width <= 400
    }
    private var keyboardHeight: NSLayoutConstraint?
    private var lastRestrictionEvent: UInt64?
    private var reportedReducedSuggestions = false
    private var isLandscape: Bool { traitCollection.verticalSizeClass == .compact }

    private lazy var session = KeyboardInputSession(
        proxy: UIKitDocument(self),
        predictionAvailable: { [weak self] in self?.loader.engine != nil },
        predict: { [weak self] text in
            guard let loader = self?.loader else { return nil }
            return loader.engine?.keyboardForms(for: text, scorer: loader.scorer, predictor: loader.predictor)
        }
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        // Keep UIKit's root input view so it can negotiate its size and forward
        // appearance and input-mode transitions from the remote host.
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface)
        NSLayoutConstraint.activate([
            surface.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            surface.topAnchor.constraint(equalTo: view.topAnchor),
            surface.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        inputView?.allowsSelfSizing = true
        surface.systemGlobeButton.addTarget(
            self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents
        )
        loader.onReady = { [weak self] in
            guard let self, self.isAttached else { return }
            self.reportedReducedSuggestions = false
            self.render(self.session.refreshPrediction())
        }
        surface.onAction = { [weak self] action in
            guard let self else { return }
            self.handle(action, token: self.captureInput())
        }
        surface.captureAction = { [weak self] in
            let token = self?.captureInput()
            return { [weak self] action in self?.handle(action, token: token) }
        }
        registerForTraitChanges([UITraitVerticalSizeClass.self, UITraitUserInterfaceStyle.self,
                                 UITraitPreferredContentSizeCategory.self]) { (controller: KeyboardViewController, _) in
            controller.renderIfAttached()
            if controller.isAttached { controller.refreshModeSwitcher() }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        surface.resetLayer()
        loader.prepare()
        updateKeyboardHeight()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isAttached = true
        lastNeedsGlobe = nil
        render(session.activate())
        updateKeyboardHeight()
        // The remote connection may not be ready during initial appearance.
        DispatchQueue.main.async { [weak self] in
            self?.refreshModeSwitcher()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateKeyboardHeight()
        if isAttached && lastFloatingPad != floatingPad { refreshModeSwitcher() }
    }

    private func refreshModeSwitcher() {
        guard isAttached, viewIfLoaded?.window != nil, TKDocumentIdentifier(textDocumentProxy) != nil else { return }
        lastFloatingPad = floatingPad
        let needed = !floatingPad && needsInputModeSwitchKey
        if lastNeedsGlobe != needed {
            lastNeedsGlobe = needed
            render(session.state)
        }
    }

    private func updateKeyboardHeight() {
        guard view.bounds.width > 0 else { return }
        let layout = KeyboardSurfaceViewport(
            bounds: view.bounds, safeAreaInsets: view.safeAreaInsets,
            idiom: traitCollection.userInterfaceIdiom, isLandscape: isLandscape, scale: traitCollection.displayScale
        )
        let height = layout.pixel(layout.preferredHeight)
        if keyboardHeight == nil {
            let constraint = view.heightAnchor.constraint(equalToConstant: height)
            constraint.priority = UILayoutPriority(999)
            constraint.identifier = "Tashkeel.keyboard.height"
            constraint.isActive = true
            keyboardHeight = constraint
        }
        if keyboardHeight?.constant != height { keyboardHeight?.constant = height }
        let size = CGSize(width: view.bounds.width, height: height)
        if preferredContentSize != size { preferredContentSize = size }
    }

    override func viewWillDisappear(_ animated: Bool) {
        isAttached = false
        session.deactivate()
        surface.cancelInteractions()
        surface.reportFeedback(nil)
        surface.update(snapshot: KeyboardSurfaceSnapshot(), traits: KeyboardSurfaceTraits())
        super.viewWillDisappear(animated)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        loader.discard()
        if isAttached {
            render(session.refreshPrediction())
        }
    }

    private func captureInput() -> KeyboardInputToken? {
        guard isAttached else { return nil }
        let token = session.beginInput()
        let state = session.state
        if state.generation != displayedGeneration { render(state) }
        return token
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
        guard isAttached else { return }
        let state = session.proxyDidChange(duringCursorDrag: surface.isDraggingCursor)
        if !session.isPerformingProxyOperation {
            if lastNeedsGlobe == nil { refreshModeSwitcher() }
            render(state)
        }
    }

    private func handle(_ action: KeyboardSurfaceAction, token: KeyboardInputToken?) {
        guard isAttached, let token else { return }
        if loader.engine == nil { loader.prepare() }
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
        case let .acceptCandidate(mode, revision, variant):
            operation = .chooseCandidate(mode: mode, revision: revision, variant: variant)
        case let .moveCursor(offset, revision):
            operation = .scrub(offset: offset, finishingPendingRevision: revision)
        case .dismissKeyboard:
            render(session.perform(.cancel, token: token))
            dismissKeyboard()
            return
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
        // A remote UIInputView can keep its launch appearance after the host
        // switches themes. Forward the current controller trait to the entire key tree.
        let appearance = traitCollection.userInterfaceStyle
        if surface.overrideUserInterfaceStyle != appearance {
            surface.overrideUserInterfaceStyle = appearance
        }
        let needsGlobe = lastNeedsGlobe ?? false
        let rtl = state.hasPendingWord || CursorDirection.isRTL(
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput,
            defaultRTL: proxy.keyboardType != .URL && proxy.keyboardType != .emailAddress
        )
        surface.update(
            snapshot: KeyboardSurfaceSnapshot(
                mode: state.mode, revision: state.revision, hasPendingWord: state.hasPendingWord,
                candidates: state.candidates
            ),
            traits: KeyboardSurfaceTraits(
                needsInputModeSwitchKey: needsGlobe, keyboardType: proxy.keyboardType ?? .default,
                returnKeyType: proxy.returnKeyType ?? .default, isReturnKeyEnabled: state.isReturnEnabled,
                isLandscape: isLandscape, cursorDirection: rtl ? .rightToLeft : .leftToRight
            )
        )
        let feedback: KeyboardSurfaceFeedback?
        switch state.feedback {
        case .contextUnavailable: feedback = .contextUnavailable
        case .fieldRestricted:
            guard let event = state.fieldRestrictionEvent, lastRestrictionEvent != event else { return }
            lastRestrictionEvent = event
            feedback = .fieldRestricted
        case .invalidMark, .markUnavailable: feedback = .markUnavailable
        case .invalidPrediction: feedback = .invalidPrediction
        case .predictionUnavailable: feedback = .engineUnavailable
        case .selectionTooLong: feedback = .inputTooLong
        case .documentChanged: feedback = .editNotApplied
        case nil where state.hasPendingWord && loader.hasReducedSuggestions && !reportedReducedSuggestions:
            reportedReducedSuggestions = true
            feedback = .reducedSuggestions
        case .compositionCancelled, .finishPendingWord, nil: feedback = nil
        }
        surface.reportFeedback(feedback)
    }
}
