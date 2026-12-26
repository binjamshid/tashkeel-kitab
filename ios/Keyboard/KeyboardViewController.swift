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
    private let loader = KeyboardEngineLoader(
        fontURL: Bundle.main.url(forResource: "TashkeelKitab", withExtension: "ttf")
    )
    private var isAttached = false
    private var displayedGeneration: UInt64?
    private var lastNeedsGlobe: Bool?
    private var keyboardHeight: NSLayoutConstraint?
    private var lastRestrictionEvent: UInt64?
    private var isLandscape: Bool { traitCollection.verticalSizeClass == .compact }

    private lazy var session = KeyboardInputSession(
        proxy: UIKitDocument(self),
        predictionAvailable: { [weak self] in self?.loader.engine != nil },
        predict: { [weak self] text in self?.loader.engine?.forms(for: text) }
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
        lastNeedsGlobe = needsInputModeSwitchKey
        render(session.activate())
        updateKeyboardHeight()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateKeyboardHeight()
        if isAttached, lastNeedsGlobe != needsInputModeSwitchKey {
            lastNeedsGlobe = needsInputModeSwitchKey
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
        let state = session.proxyDidChange()
        if !session.isPerformingProxyOperation { render(state) }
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
        case let .acceptCandidate(mode, revision):
            operation = .chooseCandidate(mode: mode, revision: revision)
        case let .moveCursor(offset, revision):
            operation = .scrub(offset: offset, finishingPendingRevision: revision)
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
        let needsGlobe = lastNeedsGlobe ?? false
        let rtl = state.hasPendingWord || CursorDirection.isRTL(
            before: proxy.documentContextBeforeInput, after: proxy.documentContextAfterInput,
            defaultRTL: proxy.keyboardType != .URL && proxy.keyboardType != .emailAddress
        )
        surface.update(
            snapshot: KeyboardSurfaceSnapshot(
                mode: state.mode, revision: state.revision, hasPendingWord: state.hasPendingWord,
                candidates: state.candidates.map { KeyboardSurfaceCandidate(mode: $0.mode, text: $0.text) }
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
        case .compositionCancelled, .finishPendingWord, nil: feedback = nil
        }
        surface.reportFeedback(feedback)
    }
}
