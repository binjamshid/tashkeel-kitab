import UIKit

@MainActor
final class KeyboardSurfaceView: UIInputView, UIInputViewAudioFeedback {
    enum Timing {
        static let alternates: TimeInterval = 0.38
        static let deleteDelay: TimeInterval = 0.42
        static let deleteInterval: TimeInterval = 0.085
        static let scrub: TimeInterval = 0.35
    }

    private enum Zone {
        case keys, strip, modeMenu
    }

    private enum Phase {
        case tap, alternates, deleting, scrubbing
    }

    private final class Track {
        let id: ObjectIdentifier
        let sequence: UInt64
        let zone: Zone
        let origin: CGPoint
        let originalKey: KeyboardControlSpec
        var isFlick = false
        var dispatch: DispatchAction?
        let initialReturn: KeyboardControlSpec?
        let cursorDirection: UIUserInterfaceLayoutDirection
        var pendingRevision: UInt64?
        var key: KeyboardControlSpec?
        var point: CGPoint
        var phase: Phase = .tap
        var timer: Timer?
        var didDelete = false
        var didMoveCursor = false
        var scrub: KeyboardSpaceScrub?

        init(
            id: ObjectIdentifier, sequence: UInt64, zone: Zone, key: KeyboardControlSpec, point: CGPoint,
            pendingRevision: UInt64?, initialReturn: KeyboardControlSpec?,
            cursorDirection: UIUserInterfaceLayoutDirection
        ) {
            self.id = id
            self.sequence = sequence
            self.zone = zone
            self.origin = point
            self.originalKey = key
            self.key = key
            self.point = point
            self.pendingRevision = pendingRevision
            self.initialReturn = initialReturn
            self.cursorDirection = cursorDirection
        }
    }

    private struct Popup {
        let anchorID: String
        let owner: UInt64?
        var options: [KeyboardControlSpec]
        var selected: Int?
        var layout: KeyboardSurfacePopupLayout?
    }

    /// Install the controller's handleInputModeList(from:with:) target for .allTouchEvents.
    var systemGlobeButton: UIButton { globe }
    typealias DispatchAction = (KeyboardSurfaceAction) -> Void
    var onAction: DispatchAction?
    // Bind a touch to the field that was active when the finger landed, including held actions.
    var captureAction: (() -> DispatchAction)?
    var enableInputClicksWhenVisible: Bool { true }
    var isDraggingCursor: Bool { tracks.values.contains { $0.didMoveCursor } }

    private let strings: KeyboardSurfaceStrings
    private let keys: KeyboardSurfaceKeys
    private let registerTimer: (Timer) -> Void
    private let globe = KeyboardSurfaceButton()
    private let popupPanel = UIView()
    private let reviewOverlay = UIView()
    private let reviewPanel = UIView()
    private let reviewText = UITextView()
    private let reviewClose = UIButton(type: .system)
    private let reviewTitle = UILabel()
    private let reviewNext = UIButton(type: .system)
    private let reviewApply = UIButton(type: .system)
    private var reviewedChoice: KeyboardSurfaceCandidate?
    private let pressPreview = UILabel()
    private let feedbackLabel = UILabel()
    private let rawFallbackLabel = UILabel()
    private var buttonViews: [String: KeyboardSurfaceButton] = [:]
    private var dividerViews: [UIView] = []
    private var popupButtons: [KeyboardSurfaceButton] = []
    private var traits = KeyboardSurfaceTraits()
    private var snapshot = KeyboardSurfaceSnapshot()
    private var currentLayer = KeyboardSurfaceLayer.letters
    private var layout: KeyboardSurfaceLayout?
    private var popup: Popup?
    private var feedback: KeyboardSurfaceFeedback?
    private var feedbackTimer: Timer?
    private var tracks: [ObjectIdentifier: Track] = [:]
    private var order = KeyboardTouchOrder<(KeyboardControlCommand, DispatchAction?)>()
    private var generation: UInt64 = 0
    private var isDraining = false
    private var reviewAnchorID: String?
    private var isReviewing: Bool { reviewAnchorID != nil }
    private var mostRecentPress: ObjectIdentifier?
    private var previousBounds = CGRect.zero
    private var lastFittingHeight: CGFloat = 0

    convenience init(strings: KeyboardSurfaceStrings = .init()) {
        self.init(strings: strings, registerTimer: { RunLoop.main.add($0, forMode: .common) })
    }

    init(strings: KeyboardSurfaceStrings = .init(), registerTimer: @escaping (Timer) -> Void) {
        self.strings = strings
        self.keys = KeyboardSurfaceKeys(strings: strings)
        self.registerTimer = registerTimer
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: 247), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
                                 UITraitPreferredContentSizeCategory.self, UITraitLayoutDirection.self,
                                 UITraitDisplayScale.self]) { (view: KeyboardSurfaceView, _) in
            view.setNeedsLayout()
        }
        isMultipleTouchEnabled = true
        isAccessibilityElement = false
        accessibilityIdentifier = "keyboard.surface"
        clipsToBounds = true

        globe.isHidden = true
        globe.addTarget(self, action: #selector(globeTouchDown), for: .touchDown)
        addSubview(globe)

        popupPanel.isHidden = true
        popupPanel.isAccessibilityElement = false
        popupPanel.accessibilityIdentifier = "keyboard.alternates"
        popupPanel.accessibilityViewIsModal = true
        popupPanel.layer.cornerRadius = 18
        popupPanel.layer.cornerCurve = .continuous
        popupPanel.layer.shadowRadius = 7
        popupPanel.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(popupPanel)

        reviewOverlay.isHidden = true
        reviewOverlay.accessibilityIdentifier = "keyboard.candidate.review"
        reviewOverlay.accessibilityViewIsModal = true
        reviewOverlay.accessibilityPerformEscapeBlock = { [weak self] in
            self?.accessibilityPerformEscape() ?? false
        }
        addSubview(reviewOverlay)
        reviewPanel.layer.cornerRadius = 10
        reviewPanel.clipsToBounds = true
        reviewOverlay.addSubview(reviewPanel)

        reviewText.accessibilityIdentifier = "keyboard.candidate.preview"
        reviewText.isEditable = false
        reviewText.isSelectable = false
        reviewText.isAccessibilityElement = true
        reviewText.accessibilityLanguage = "ar"
        reviewText.backgroundColor = .clear
        reviewText.textColor = .label
        reviewText.semanticContentAttribute = .forceRightToLeft
        reviewText.textContainer.lineBreakMode = .byCharWrapping
        reviewText.textContainerInset = UIEdgeInsets(top: 0, left: 12, bottom: 8, right: 12)
        reviewText.contentInsetAdjustmentBehavior = .never
        reviewPanel.addSubview(reviewText)

        reviewClose.accessibilityIdentifier = "keyboard.candidate.close"
        reviewClose.accessibilityLabel = strings["review.close"]
        reviewClose.setImage(
            UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)),
            for: .normal
        )
        reviewClose.tintColor = .secondaryLabel
        reviewClose.addTarget(self, action: #selector(closeReview), for: .touchUpInside)
        reviewPanel.addSubview(reviewClose)
        reviewTitle.textAlignment = .center
        reviewTitle.adjustsFontSizeToFitWidth = true
        reviewTitle.minimumScaleFactor = 0.65
        reviewTitle.isAccessibilityElement = true
        reviewTitle.accessibilityTraits = .header
        reviewTitle.accessibilityIdentifier = "keyboard.candidate.title"
        reviewPanel.addSubview(reviewTitle)
        reviewNext.accessibilityIdentifier = "keyboard.candidate.next"
        reviewNext.accessibilityLabel = strings["review.next"]
        reviewNext.setImage(UIImage(systemName: "chevron.forward"), for: .normal)
        reviewNext.addTarget(self, action: #selector(nextReading), for: .touchUpInside)
        reviewPanel.addSubview(reviewNext)
        reviewApply.accessibilityIdentifier = "keyboard.candidate.apply"
        reviewApply.setImage(UIImage(systemName: "checkmark.circle.fill"), for: .normal)
        reviewApply.addTarget(self, action: #selector(applyReading), for: .touchUpInside)
        reviewPanel.addSubview(reviewApply)
        for button in [reviewApply, reviewNext, reviewClose] { button.isExclusiveTouch = true }
        reviewOverlay.accessibilityElements = [reviewTitle, reviewText, reviewNext, reviewApply, reviewClose]

        pressPreview.isHidden = true
        pressPreview.isUserInteractionEnabled = false
        pressPreview.isAccessibilityElement = false
        pressPreview.textAlignment = .center
        pressPreview.layer.cornerRadius = 8
        pressPreview.layer.shadowColor = UIColor.black.cgColor
        pressPreview.layer.shadowOpacity = 0.22
        pressPreview.layer.shadowRadius = 3
        pressPreview.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(pressPreview)

        feedbackLabel.isHidden = true
        feedbackLabel.isUserInteractionEnabled = false
        feedbackLabel.textAlignment = .center
        feedbackLabel.numberOfLines = 2
        feedbackLabel.adjustsFontSizeToFitWidth = true
        feedbackLabel.minimumScaleFactor = 0.78
        feedbackLabel.textColor = .secondaryLabel
        feedbackLabel.isAccessibilityElement = true
        feedbackLabel.accessibilityIdentifier = "keyboard.feedback"
        addSubview(feedbackLabel)

        rawFallbackLabel.isHidden = true
        rawFallbackLabel.isUserInteractionEnabled = false
        rawFallbackLabel.isAccessibilityElement = true
        rawFallbackLabel.accessibilityIdentifier = "keyboard.candidate.rawFallback"
        rawFallbackLabel.accessibilityLabel = strings["candidate.rawFallback.accessibility"]
        rawFallbackLabel.text = strings["candidate.rawFallback"]
        rawFallbackLabel.textAlignment = .center
        rawFallbackLabel.textColor = .secondaryLabel
        rawFallbackLabel.adjustsFontSizeToFitWidth = true
        rawFallbackLabel.minimumScaleFactor = 0.7
        addSubview(rawFallbackLabel)

        NotificationCenter.default.addObserver(
            self, selector: #selector(boldTextChanged), name: UIAccessibility.boldTextStatusDidChangeNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init(strings:)") }

    /// Refreshes presentation only. Call cancelInteractions() when the session's input generation changes.
    func update(snapshot: KeyboardSurfaceSnapshot, traits: KeyboardSurfaceTraits) {
        if self.traits.keyboardType != traits.keyboardType {
            cancelInteractions()
            currentLayer = KeyboardSurfaceLayer(keyboardType: traits.keyboardType)
        } else if self.traits.needsInputModeSwitchKey != traits.needsInputModeSwitchKey
            || self.traits.isLandscape != traits.isLandscape
        {
            cancelInteractions()
        } else if snapshot.revision != self.snapshot.revision {
            dismissReview()
        }
        self.traits = traits
        self.snapshot = snapshot
        if popup != nil && popup?.owner == nil {
            popup?.options = modeOptions()
        }
        updateHeight()
        setNeedsLayout()
    }

    /// Drops held, lifted-but-queued and repeating interactions without sending another action.
    func cancelInteractions() {
        cancelTrackedTouches()
        reportFeedback(nil)
        dismissPopup(notifyAccessibility: false)
        dismissReview()
        updateHighlights()
    }

    private func cancelTrackedTouches(except owner: Track? = nil) {
        generation &+= 1
        for track in tracks.values where track !== owner { track.timer?.invalidate() }
        if let owner {
            tracks = [owner.id: owner]
            order.retainOnly(owner.sequence)
        } else {
            tracks.removeAll()
            order.cancelAll()
        }
        mostRecentPress = owner?.id
    }

    /// A new attachment starts on the layout appropriate to the current field.
    func resetLayer() {
        cancelInteractions()
        currentLayer = KeyboardSurfaceLayer(keyboardType: traits.keyboardType)
        setNeedsLayout()
    }

    /// Each call reports one transient event. Persistent raw fallback belongs to the snapshot.
    func reportFeedback(_ feedback: KeyboardSurfaceFeedback?) {
        feedbackTimer?.invalidate()
        feedbackTimer = nil
        self.feedback = feedback
        if let feedback {
            if !isReviewing {
                UIAccessibility.post(notification: .announcement, argument: strings["feedback." + feedback.rawValue])
            }
            feedbackTimer = schedule(after: 2.75) { [weak self] in
                self?.reportFeedback(nil)
            }
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if previousBounds != .zero && previousBounds != bounds {
            cancelInteractions()
        }
        previousBounds = bounds
        updateHeight()
        let viewport = makeViewport()
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let direction: UIUserInterfaceLayoutDirection = rtl ? .rightToLeft : .leftToRight
        let showsFeedback = feedback != nil && !snapshot.hasPendingWord && snapshot.candidates.isEmpty
        let strip = keys.strip(snapshot: snapshot, localeDirection: direction, showMenu: showsFeedback)
        let showsRawFallback = snapshot.isUsingRawFallback
        var statusWidth: CGFloat = 0
        if showsRawFallback {
            rawFallbackLabel.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                for: .systemFont(ofSize: 12, weight: UIAccessibility.isBoldTextEnabled ? .semibold : .regular),
                maximumPointSize: 17, compatibleWith: traitCollection
            )
            statusWidth = min(bounds.width * 0.37, ceil(rawFallbackLabel.intrinsicContentSize.width) + 14)
        }
        let visibleStrip = showsFeedback ? strip.filter { $0.command == .showModes } : strip
        if !viewport.isWidePad {
            switch currentLayer {
            case .latin, .latinShift, .arabicShift: currentLayer = .letters
            default: break
            }
        }
        let padRows = viewport.isWidePad ? keys.padRows(layer: currentLayer, traits: traits, snapshot: snapshot) : []
        let rows = padRows.isEmpty ? keys.rows(layer: currentLayer, traits: traits, snapshot: snapshot) : padRows
        let keyboard = KeyboardSurfaceLayout(
            viewport: viewport, strip: strip, rows: rows,
            leadingStatusWidth: statusWidth, stripDirection: direction
        )
        layout = keyboard
        let stripIDs = Set(visibleStrip.map(\.id))
        let stripSlots = keyboard.strip.filter { stripIDs.contains($0.key.id) }
        let slots = stripSlots + keyboard.rows.flatMap { $0 }
        configureButtons(slots, viewport: viewport)
        layoutStripDividers(slots: showsFeedback ? [] : keyboard.strip, viewport: viewport)
        layoutFeedback(visible: showsFeedback, in: keyboard.stripFrame, excluding: stripSlots, rtl: rtl)
        rawFallbackLabel.isHidden = !showsRawFallback
        rawFallbackLabel.frame = keyboard.stripStatusFrame.insetBy(dx: min(5, keyboard.stripStatusFrame.width / 2), dy: 0)
        layoutPopup(viewport: viewport)
        layoutReview()
        updateHighlights()
        updateAccessibilityOrder(strip: stripSlots, rows: keyboard.rows, rtl: rtl)
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        updateHeight()
        setNeedsLayout()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            cancelInteractions()
            globe.cancelTracking(with: nil)
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if isReviewing {
            return hit.isDescendant(of: reviewOverlay) ? hit : reviewOverlay
        }
        if popup == nil && !globe.isHidden && globe.frame.contains(point) {
            return globe
        }
        return self
    }

    override func accessibilityPerformEscape() -> Bool {
        if isReviewing {
            closeReview()
            return true
        }
        if popup != nil {
            cancelTrackedTouches()
            dismissPopup()
            return true
        }
        return super.accessibilityPerformEscape()
    }

    private func makeViewport() -> KeyboardSurfaceViewport {
        KeyboardSurfaceViewport(
            bounds: bounds, safeAreaInsets: safeAreaInsets, idiom: traitCollection.userInterfaceIdiom,
            isLandscape: traits.isLandscape, scale: traitCollection.displayScale
        )
    }

    private func updateHeight() {
        let viewport = makeViewport()
        let height = viewport.pixel(viewport.preferredHeight)
        guard lastFittingHeight != height else { return }
        lastFittingHeight = height
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: makeViewport().preferredHeight)
    }

    override func systemLayoutSizeFitting(_ targetSize: CGSize,
        withHorizontalFittingPriority horizontalFittingPriority: UILayoutPriority,
        verticalFittingPriority: UILayoutPriority) -> CGSize {
        var result = super.systemLayoutSizeFitting(targetSize,
            withHorizontalFittingPriority: horizontalFittingPriority,
            verticalFittingPriority: verticalFittingPriority)
        if verticalFittingPriority != .required { result.height = makeViewport().preferredHeight }
        return result
    }

    private func configureButtons(_ slots: [KeyboardSurfaceLayout.Slot], viewport: KeyboardSurfaceViewport) {
        let valid = Set(slots.map { $0.key.id })
        for id in Array(buttonViews.keys) where !valid.contains(id) {
            buttonViews.removeValue(forKey: id)?.removeFromSuperview()
        }
        globe.isHidden = !slots.contains(where: { $0.key.command == .globe })
        for slot in slots {
            let key = slot.key
            let button: KeyboardSurfaceButton
            if key.command == .globe {
                button = globe
            } else if let existing = buttonViews[key.id] {
                button = existing
            } else {
                button = KeyboardSurfaceButton()
                buttonViews[key.id] = button
                addSubview(button)
            }

            let activation: (() -> Bool)? =
                key.command == .globe
                ? nil
                : { [weak self] in
                    guard key.isEnabled, let self, !self.isReviewing, self.popup == nil else { return false }
                    self.cancelInteractions()
                    self.perform(key.command, anchorID: key.id)
                    return true
                }
            let changed = button.configure(
                key, target: slot.target, capFrame: slot.cap, wide: viewport.isWidePad, returnCutout: slot.returnCutout,
                onActivate: activation)
            guard changed else { continue }
            var alternatives = key.alternatives
            if key.command == .showModes { alternatives = modeOptions() }
            var actions = alternatives.map { option in
                UIAccessibilityCustomAction(name: option.label) { [weak self] _ in
                    guard let self, !self.isReviewing, self.popup == nil else { return false }
                    self.cancelInteractions()
                    self.perform(option.command, anchorID: option.id)
                    return true
                }
            }
            if key.command == .action(.space) {
                actions += [
                    cursorAccessibilityAction(toPhysicalRight: false), cursorAccessibilityAction(toPhysicalRight: true),
                ]
            }
            if key.reviewText != nil {
                actions.append(UIAccessibilityCustomAction(name: strings["review.open"]) { [weak self] _ in
                    self?.showReview(for: key) ?? false
                })
            }
            button.accessibilityCustomActions = actions.isEmpty ? nil : actions
        }
    }

    private func cursorAccessibilityAction(toPhysicalRight: Bool) -> UIAccessibilityCustomAction {
        let label = strings[toPhysicalRight ? "cursor.right" : "cursor.left"]
        return UIAccessibilityCustomAction(name: label) { [weak self] _ in
            guard let self, !self.isReviewing, self.popup == nil else { return false }
            self.cancelInteractions()
            let step = toPhysicalRight ? 1 : -1
            let offset = self.traits.cursorDirection == .rightToLeft ? -step : step
            self.onAction?(.moveCursor(offset: offset, finishingPendingRevision: self.pendingRevision))
            return true
        }
    }

    private func layoutStripDividers(slots: [KeyboardSurfaceLayout.Slot], viewport: KeyboardSurfaceViewport) {
        let count = max(0, slots.count - 1)
        while dividerViews.count < count {
            let divider = UIView()
            divider.isUserInteractionEnabled = false
            divider.isAccessibilityElement = false
            addSubview(divider)
            dividerViews.append(divider)
        }
        for (index, divider) in dividerViews.enumerated() {
            divider.isHidden = index >= count
            guard index < count else { continue }
            let target = slots[index].target
            let height = min(22, target.height * 0.59)
            let pixel = 1 / max(1, viewport.scale)
            divider.backgroundColor = .separator
            divider.frame = CGRect(
                x: target.maxX, y: viewport.pixel(target.midY - height / 2),
                width: pixel, height: height)
        }
    }

    private func layoutFeedback(
        visible: Bool, in band: CGRect, excluding slots: [KeyboardSurfaceLayout.Slot],
        rtl: Bool
    ) {
        feedbackLabel.isHidden = !visible
        guard visible, let feedback else { return }
        feedbackLabel.text = strings["feedback." + feedback.rawValue]
        feedbackLabel.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
            for: .systemFont(ofSize: 13, weight: UIAccessibility.isBoldTextEnabled ? .semibold : .regular),
            maximumPointSize: 18, compatibleWith: traitCollection
        )
        let reserved = slots.reduce(CGFloat(0)) { $0 + $1.target.width }
        feedbackLabel.frame = CGRect(
            x: band.minX + (rtl ? reserved : 0) + 5, y: band.minY,
            width: max(0, band.width - reserved - 10), height: band.height
        )
        bringSubviewToFront(feedbackLabel)
    }

    private func updateAccessibilityOrder(
        strip: [KeyboardSurfaceLayout.Slot], rows: [[KeyboardSurfaceLayout.Slot]],
        rtl: Bool
    ) {
        if isReviewing {
            accessibilityElements = [reviewOverlay]
            return
        }
        if !popupPanel.isHidden {
            accessibilityElements = popupButtons.filter { !$0.isHidden }
            return
        }
        let orderedStrip = rtl ? Array(strip.reversed()) : strip
        let buttonOrder = (orderedStrip + rows.flatMap { $0 }).compactMap { slot -> KeyboardSurfaceButton? in
            slot.key.command == .globe ? globe : buttonViews[slot.key.id]
        }
        var children: [Any] = buttonOrder
        if !rawFallbackLabel.isHidden { children.insert(rawFallbackLabel, at: 0) }
        if !feedbackLabel.isHidden { children.insert(feedbackLabel, at: 0) }
        accessibilityElements = children
    }

    @objc private func boldTextChanged() {
        for button in buttonViews.values { button.setNeedsLayout() }
        for button in popupButtons { button.setNeedsLayout() }
        globe.setNeedsLayout()
        setNeedsLayout()
    }

    @objc private func globeTouchDown() {
        guard !isReviewing, popup == nil else { return }
        cancelInteractions()
        onAction?(.cancel)
    }

    private var pendingRevision: UInt64? { snapshot.hasPendingWord ? snapshot.revision : nil }

    // MARK: Touches

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let started = touches.sorted { first, second in
            if first.timestamp != second.timestamp { return first.timestamp < second.timestamp }
            let a = first.location(in: self)
            let b = second.location(in: self)
            return a.y == b.y ? a.x < b.x : a.y < b.y
        }
        beginTouches(started.map { (ObjectIdentifier($0), $0.location(in: self)) })
    }

    func beginTouches(_ contacts: [(id: ObjectIdentifier, point: CGPoint)]) {
        for (id, point) in contacts {
            let hadPopup = popup != nil
            beginTouch(id: id, at: point)
            // A tap outside the mode menu dismisses it. No contact in that batch types through.
            if hadPopup && popup == nil { break }
        }
    }

    func beginTouch(id: ObjectIdentifier, at point: CGPoint) {
        guard !isDraggingCursor else { return }
        guard !isReviewing, !globe.isTracking, tracks[id] == nil, let layout else { return }
        let key: KeyboardControlSpec
        let zone: Zone
        if let popup {
            guard popup.owner == nil, tracks.isEmpty else { return }
            if let index = popup.layout?.options.firstIndex(where: { $0.contains(point) }) {
                key = popup.options[index]
                zone = .modeMenu
            } else {
                dismissPopup()
                return
            }
        } else {
            let inStrip = layout.stripFrame.contains(point)
            guard let hit = layout.key(at: point, inStrip: inStrip),
                hit.command != .globe, hit.isEnabled, isVisible(hit)
            else { return }
            key = hit
            zone = inStrip ? .strip : .keys
        }

        let visibleRevision = pendingRevision
        let cursorDirection = traits.cursorDirection
        let touchGeneration = generation
        let dispatch = captureAction?() ?? onAction
        if generation != touchGeneration {
            // Capture can detect a host change before UIKit sends its callback. Old
            // interactions have already been cancelled. Only a new, still-visible
            // letter may start here, never the old confirmation or deletion.
            guard zone == .keys, case let .action(.text(value)) = key.command,
                  let scalar = KeyboardArabicEditing.singleScalar(in: value),
                  KeyboardArabicEditing.isBase(scalar) else { return }
            layoutIfNeeded()
            guard self.layout?.key(at: point, inStrip: false)?.id == key.id else { return }
        }
        let track = Track(
            id: id, sequence: order.begin(), zone: zone, key: key, point: point, pendingRevision: visibleRevision,
            initialReturn: layout.slot(id: "key.return")?.key, cursorDirection: cursorDirection
        )
        track.dispatch = dispatch
        tracks[id] = track
        mostRecentPress = id
        armHold(for: track)
        updateHighlights()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        moveTouches(touches.map { (ObjectIdentifier($0), $0.location(in: self)) })
    }

    func moveTouches(_ contacts: [(id: ObjectIdentifier, point: CGPoint)]) {
        guard !isReviewing else { return }
        for (id, point) in contacts {
            if let track = tracks[id] { move(track, to: point) }
        }
        updateHighlights()
        drain()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endTouches(touches.map { (ObjectIdentifier($0), $0.location(in: self)) })
    }

    func endTouches(_ contacts: [(id: ObjectIdentifier, point: CGPoint)]) {
        guard !isReviewing else { return }
        for (id, point) in contacts {
            guard let track = tracks[id] else { continue }
            // The lift point can differ from the last reported move. It cannot initiate a cursor step.
            move(track, to: point, ending: true)
            guard tracks[id] === track else { continue }
            let command: KeyboardControlCommand?
            switch track.phase {
            case .tap:
                if track.isFlick, let alternate = track.originalKey.flickAction {
                    command = .action(alternate)
                } else {
                    command = track.key?.command
                }
            case .alternates:
                if let popup, popup.owner == track.sequence, let selected = popup.selected {
                    command = popup.options[selected].command
                } else {
                    command = nil
                }
            case .deleting:
                command = track.didDelete ? nil : .action(.delete)
            case .scrubbing:
                command = nil
            }
            finish(track, command: command)
        }
        updateHighlights()
        drain()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if let track = tracks[ObjectIdentifier(touch)] { finish(track, command: nil) }
        }
        updateHighlights()
        drain()
    }

    private func move(_ track: Track, to point: CGPoint, ending: Bool = false) {
        if let popup, !(popup.owner.map { $0 == track.sequence } ?? (track.zone == .modeMenu)) {
            finish(track, command: nil)
            return
        }
        track.point = point
        guard let layout, layout.bounds.contains(point) else {
            finish(track, command: nil)
            return
        }
        switch track.phase {
        case .alternates:
            if let popup, let anchor = layout.slot(id: popup.anchorID)?.target {
                self.popup?.selected = popup.layout?.selection(at: point, anchor: anchor)
            }
        case .deleting:
            if layout.key(at: point, inStrip: false)?.command != .action(.delete) {
                finish(track, command: nil)
            }
        case .scrubbing:
            if !ending {
                scrub(track, to: point.x)
            }
        case .tap:
            moveTap(track, to: point, in: layout, ending: ending)
        }
    }

    private func moveTap(_ track: Track, to point: CGPoint, in layout: KeyboardSurfaceLayout, ending: Bool) {
        switch track.zone {
        case .strip:
            if layout.key(at: point, inStrip: true)?.id != track.key?.id {
                finish(track, command: nil)
            }
        case .modeMenu:
            if let popup, let index = popup.layout?.options.firstIndex(where: { $0.contains(point) }) {
                track.key = popup.options[index]
            } else {
                finish(track, command: nil)
            }
        case .keys:
            if let slot = layout.slot(id: track.originalKey.id), track.originalKey.flickAction != nil {
                let dx = abs(point.x - track.origin.x)
                let dy = point.y - track.origin.y
                let threshold = min(18, slot.target.height * 0.25)
                track.isFlick = dy >= threshold && dy <= slot.target.height * 1.12
                    && dx <= min(32, slot.target.width * 0.45) && dy > dx
                if track.isFlick {
                    track.timer?.invalidate()
                    track.timer = nil
                    track.key = track.originalKey
                    return
                }
            }
            var next = layout.key(at: point, inStrip: false)
            if next?.id == "key.return" { next = track.initialReturn }
            if next?.command == .globe || next?.isEnabled == false {
                next = nil
            }
            if next?.id != track.key?.id {
                track.key = next
                track.timer?.invalidate()
                track.timer = nil
                if !ending { armHold(for: track) }
            }
        }
    }

    private func finish(_ track: Track, command: KeyboardControlCommand?) {
        track.timer?.invalidate()
        tracks.removeValue(forKey: track.id)
        order.finish(track.sequence, action: command.map { ($0, track.dispatch) })
        if popup?.owner == track.sequence {
            dismissPopup()
        } else if track.zone == .modeMenu && popup != nil {
            if command == nil {
                order.cancelAll()
            } else {
                dismissPopup()
            }
        }
    }

    private func drain() {
        guard !isDraining, !isReviewing, popup == nil else { return }
        isDraining = true
        defer { isDraining = false }
        while popup == nil, let (command, dispatch) = order.next() {
            perform(command, dispatch: dispatch)
        }
    }

    // MARK: Holds and dispatch

    private func armHold(for track: Track) {
        guard let key = track.key else { return }
        let delay: TimeInterval
        switch key.command {
        case .action(.delete): delay = Timing.deleteDelay
        case .action(.space): delay = Timing.scrub
        default:
            guard !key.alternatives.isEmpty || key.reviewText != nil else { return }
            delay = Timing.alternates
        }
        let id = track.id
        let sequence = track.sequence
        track.timer = schedule(after: delay) { [weak self] in self?.beginHold(id: id, sequence: sequence) }
    }

    private func beginHold(id: ObjectIdentifier, sequence: UInt64) {
        guard !isReviewing, popup == nil, let track = tracks[id], track.sequence == sequence,
              track.phase == .tap, let key = track.key else { return }
        track.timer = nil
        switch key.command {
        case .action(.delete):
            track.phase = .deleting
            repeatDelete(track)
            if tracks[id] === track {
                track.timer = schedule(after: Timing.deleteInterval, repeats: true) { [weak self] in
                    guard let self, let held = self.tracks[id], held.sequence == sequence else { return }
                    self.repeatDelete(held)
                }
            }
        case .action(.space):
            track.phase = .scrubbing
            track.scrub = KeyboardSpaceScrub(x: track.point.x)
        default:
            if key.reviewText != nil {
                if !showReview(for: key) {
                    finish(track, command: nil)
                    drain()
                }
            } else if !key.alternatives.isEmpty, !globe.isTracking {
                cancelTrackedTouches(except: track)
                track.phase = .alternates
                popup = Popup(anchorID: key.id, owner: track.sequence, options: key.alternatives, selected: 0)
                updateGlobeInteraction()
                layoutPopup(viewport: makeViewport())
            }
        }
        updateHighlights()
    }

    private func repeatDelete(_ track: Track) {
        guard popup == nil, order.isFirst(track.sequence) else { return }
        track.didDelete = true
        perform(.action(.delete), dispatch: track.dispatch)
    }

    private func scrub(_ track: Track, to x: CGFloat) {
        guard popup == nil, order.isFirst(track.sequence),
            let offset = track.scrub?.offset(to: x, direction: track.cursorDirection), offset != 0
        else { return }
        if !track.didMoveCursor {
            cancelTrackedTouches(except: track)
            track.didMoveCursor = true
        }
        let currentGeneration = generation
        track.dispatch?(.moveCursor(offset: offset, finishingPendingRevision: track.pendingRevision))
        if generation == currentGeneration, pendingRevision == nil {
            track.pendingRevision = nil
        }
    }

    private func perform(_ command: KeyboardControlCommand, anchorID: String? = nil, dispatch: DispatchAction? = nil) {
        guard !isReviewing, popup == nil else { return }
        switch command {
        case .layer(let layer):
            UIDevice.current.playInputClick()
            selectLayer(layer)
        case let .reviewCandidates(revision, firstHiddenID):
            _ = showReview(anchorID: "candidate.more", choiceID: firstHiddenID, revision: revision)
        case .showModes:
            cancelTrackedTouches()
            popup = Popup(anchorID: anchorID ?? "mode.menu", owner: nil, options: modeOptions(), selected: nil)
            updateGlobeInteraction()
            layoutPopup(viewport: makeViewport())
            UIAccessibility.post(notification: .layoutChanged, argument: popupButtons.first)
        case .globe:
            break
        case .action(let action):
            switch action {
            case .returnKey:
                // A Return held while an earlier letter creates a pending word must never submit it.
                guard !snapshot.hasPendingWord, traits.isReturnKeyEnabled else { return }
            case .confirmPending(let revision):
                guard pendingRevision == revision else { return }
            default:
                break
            }
            let sentInGeneration = generation
            UIDevice.current.playInputClick()
            (dispatch ?? onAction)?(action)
            guard sentInGeneration == generation else { return }
            switch (currentLayer, action) {
            case (.arabicShift, .text), (.arabicShift, .mark), (.arabicShift, .space):
                selectLayer(.letters)
            case (.latinShift, .text), (.latinShift, .space):
                selectLayer(.latin)
            case (.numbers, .space), (.symbols, .space), (.emoji, .space):
                selectLayer(.letters)
            default:
                break
            }
        }
    }

    private func selectLayer(_ layer: KeyboardSurfaceLayer) {
        guard currentLayer != layer else { return }
        // A layer transition ends holds on the old layout. Already lifted taps retain their intent.
        for track in Array(tracks.values) { finish(track, command: nil) }
        dismissPopup(notifyAccessibility: false)
        dismissReview()
        currentLayer = layer
        setNeedsLayout()
        layoutIfNeeded()
    }

    private func isVisible(_ key: KeyboardControlSpec) -> Bool {
        key.command == .globe ? !globe.isHidden : buttonViews[key.id] != nil
    }

    private func schedule(
        after interval: TimeInterval, repeats: Bool = false,
        _ handler: @escaping @MainActor @Sendable () -> Void
    ) -> Timer {
        let timer = Timer(timeInterval: interval, repeats: repeats) { [weak self] timer in
            guard self != nil else {
                timer.invalidate()
                return
            }
            // Production timers are registered with RunLoop.main.
            MainActor.assumeIsolated { handler() }
        }
        registerTimer(timer)
        return timer
    }

    // MARK: Popups

    private func modeOptions() -> [KeyboardControlSpec] {
        KeyboardSurfaceKeys.modes.map { mode in
            var key = keys.modeKey(mode, current: snapshot.mode)
            key.id = "mode.popup." + mode.rawValue
            return key
        }
    }

    private func layoutPopup(viewport: KeyboardSurfaceViewport) {
        guard var popup else { return }
        guard let layout, let anchor = layout.slot(id: popup.anchorID)?.target else {
            cancelTrackedTouches()
            dismissPopup(notifyAccessibility: false)
            return
        }
        let positions = KeyboardSurfacePopupLayout(
            anchor: anchor, bounds: layout.bounds, count: popup.options.count, viewport: viewport,
            isModeMenu: popup.owner == nil
        )
        popup.layout = positions
        self.popup = popup
        popupPanel.isHidden = false
        popupPanel.frame = positions.frame
        popupPanel.backgroundColor = .secondarySystemBackground
        popupPanel.layer.shadowColor = UIColor.black.cgColor
        popupPanel.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.45 : 0.22
        popupPanel.layer.borderWidth = traitCollection.accessibilityContrast == .high ? 1 : 0
        popupPanel.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        while popupButtons.count < popup.options.count {
            let button = KeyboardSurfaceButton()
            popupPanel.addSubview(button)
            popupButtons.append(button)
        }
        for (index, button) in popupButtons.enumerated() {
            button.isHidden = index >= popup.options.count
            guard !button.isHidden else { continue }
            var key = popup.options[index]
            if popup.owner != nil { key.accessibilityID = "alternate." + key.id }
            let target = positions.options[index].offsetBy(dx: -positions.frame.minX, dy: -positions.frame.minY)
            button.configure(
                key, target: target,
                capFrame: target.insetBy(
                    dx: min(2, target.width / 2),
                    dy: min(2, target.height / 2)),
                wide: viewport.isWidePad, isPopup: true
            ) { [weak self, owner = popup.owner] in
                self?.activatePopupOption(index, owner: owner) ?? false
            }
        }
        accessibilityElements = popupButtons.filter { !$0.isHidden }
        bringSubviewToFront(popupPanel)
    }

    private func activatePopupOption(_ index: Int, owner: UInt64?) -> Bool {
        guard !isReviewing, let popup, popup.owner == owner,
              popup.options.indices.contains(index) else { return false }
        let key = popup.options[index]
        if let owner {
            guard let track = tracks.values.first, track.sequence == owner else { return false }
            finish(track, command: key.command)
            updateHighlights()
            drain()
        } else {
            guard tracks.isEmpty else { return false }
            dismissPopup()
            perform(key.command, anchorID: key.id)
        }
        return true
    }

    private func updateGlobeInteraction() {
        let blocked = popup != nil || isReviewing
        globe.blocksNativeActions = blocked
        if blocked && globe.isUserInteractionEnabled { globe.cancelTracking(with: nil) }
        globe.isUserInteractionEnabled = !blocked
    }

    // MARK: Candidate review

    private func showReview(for key: KeyboardControlSpec) -> Bool {
        guard case .action(.acceptCandidate(_, let revision, _)) = key.command else { return false }
        return showReview(anchorID: key.id, choiceID: key.id, revision: revision)
    }

    private func showReview(anchorID: String, choiceID: String, revision: UInt64) -> Bool {
        guard !isReviewing, popup == nil, !globe.isTracking, layout?.slot(id: anchorID) != nil,
              revision == snapshot.revision,
              let choice = snapshot.reviewChoices.first(where: { $0.id == choiceID }) else { return false }
        // A review consumes even completed taps still waiting behind an earlier contact.
        reviewAnchorID = anchorID
        cancelTrackedTouches()
        updateGlobeInteraction()
        reviewText.isScrollEnabled = true
        reviewClose.isEnabled = true
        reviewApply.isEnabled = true
        reviewNext.isHidden = snapshot.reviewChoices.count < 2
        reviewOverlay.isHidden = false
        updateHighlights()
        accessibilityElements = [reviewOverlay]
        displayReading(choice)
        return true
    }

    private func displayReading(_ choice: KeyboardSurfaceCandidate) {
        reviewedChoice = choice
        reviewTitle.text = choice.title(in: strings)
        reviewText.text = choice.text
        reviewText.accessibilityValue = choice.text
        let apply = snapshot.hasPendingWord ? "review.insert" : "review.apply"
        let keepOriginal = !snapshot.hasPendingWord && choice.mode == .literal
        reviewApply.accessibilityLabel = strings[keepOriginal ? "review.keep" : apply]
        layoutReview()
        reviewText.setContentOffset(.zero, animated: false)
        UIAccessibility.post(notification: .layoutChanged, argument: reviewTitle)
    }

    @objc private func nextReading() {
        let choices = snapshot.reviewChoices
        guard isReviewing, let current = choices.firstIndex(where: { $0.id == reviewedChoice?.id }) else { return }
        displayReading(choices[(current + 1) % choices.count])
    }

    @objc private func applyReading() {
        guard isReviewing, let reviewedChoice else { return }
        let action = reviewedChoice.action(revision: snapshot.revision)
        dismissReview()
        perform(.action(action))
    }

    private func layoutReview() {
        guard isReviewing, let layout else { return }
        let bounds = layout.bounds
        let area = bounds.insetBy(dx: min(7, bounds.width / 2), dy: min(5, bounds.height / 2))
        reviewOverlay.frame = self.bounds
        reviewOverlay.backgroundColor = .label.withAlphaComponent(0.14)
        reviewPanel.frame = area.offsetBy(dx: -self.bounds.minX, dy: -self.bounds.minY)
        reviewPanel.backgroundColor = .secondarySystemBackground
        let font = UIFontMetrics(forTextStyle: .title3).scaledFont(
            for: .systemFont(ofSize: 24, weight: UIAccessibility.isBoldTextEnabled ? .semibold : .regular),
            compatibleWith: traitCollection
        )
        if reviewText.font != font { reviewText.font = font }
        let width = min(44, area.width / 3)
        let height = min(44, area.height)
        let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
        func controlFrame(_ x: CGFloat) -> CGRect {
            CGRect(x: rtl ? area.width - x - width : x, y: 0, width: width, height: height)
        }
        reviewClose.frame = controlFrame(0)
        reviewApply.frame = controlFrame(area.width - width)
        reviewNext.frame = controlFrame(area.width - 2 * width)
        let nextWidth = reviewNext.isHidden ? 0 : width
        reviewTitle.font = UIFontMetrics(forTextStyle: .headline).scaledFont(
            for: .systemFont(ofSize: 17, weight: .semibold), maximumPointSize: 24, compatibleWith: traitCollection)
        reviewTitle.frame = CGRect(x: rtl ? width + nextWidth : width, y: 0,
                                   width: max(0, area.width - 2 * width - nextWidth), height: height)
        reviewText.frame = CGRect(x: 0, y: height, width: area.width, height: max(0, area.height - height))
        reviewText.layoutIfNeeded()
        reviewText.accessibilityCustomActions = reviewText.contentSize.height > reviewText.bounds.height
            ? [reviewScrollAction(forward: true), reviewScrollAction(forward: false)] : nil
        bringSubviewToFront(reviewOverlay)
    }

    private func reviewScrollAction(forward: Bool) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: strings[forward ? "review.scrollForward" : "review.scrollBack"]) {
            [weak self] _ in
            guard let self, self.isReviewing else { return false }
            let text = self.reviewText
            let page = max(1, text.bounds.height - (text.font?.lineHeight ?? 0))
            let limit = max(0, text.contentSize.height - text.bounds.height)
            let offset = min(limit, max(0, text.contentOffset.y + (forward ? page : -page)))
            guard offset != text.contentOffset.y else { return false }
            text.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
            UIAccessibility.post(notification: .pageScrolled, argument: nil)
            return true
        }
    }

    private func dismissPopup(notifyAccessibility: Bool = true) {
        guard let dismissed = popup else { return }
        popup = nil
        popupPanel.isHidden = true
        updateGlobeInteraction()
        setNeedsLayout()
        if notifyAccessibility {
            UIAccessibility.post(notification: .layoutChanged, argument: buttonViews[dismissed.anchorID])
        }
    }

    private func dismissReview() {
        guard isReviewing else { return }
        reviewClose.isEnabled = false
        reviewApply.isEnabled = false
        for button in [reviewClose, reviewNext, reviewApply] { button.cancelTracking(with: nil) }
        reviewedChoice = nil
        reviewTitle.text = nil
        reviewText.isScrollEnabled = false
        reviewText.text = nil
        reviewText.accessibilityValue = nil
        reviewText.accessibilityCustomActions = nil
        reviewOverlay.isHidden = true
        reviewAnchorID = nil
        updateGlobeInteraction()
        setNeedsLayout()
    }

    @objc private func closeReview() {
        guard let anchorID = reviewAnchorID else { return }
        dismissReview()
        layoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: buttonViews[anchorID])
    }

    private func updateHighlights() {
        let pressed = Set(tracks.values.compactMap { $0.key?.id })
        let scrubbing = tracks.values.contains { $0.phase == .scrubbing }
        let flicked = Set(tracks.values.filter(\.isFlick).map { $0.originalKey.id })
        for (id, button) in buttonViews {
            button.setTracked(pressed.contains(id))
            button.setTrackpadActive(scrubbing)
            button.setFlickActive(flicked.contains(id))
        }
        for (index, button) in popupButtons.enumerated() where !button.isHidden {
            guard let popup, popup.options.indices.contains(index) else { continue }
            button.setTracked(popup.selected == index || pressed.contains(popup.options[index].id))
        }
        layoutPressPreview()
    }

    private func layoutPressPreview() {
        pressPreview.isHidden = true
        guard let layout, !makeViewport().isWidePad, popup == nil, !isReviewing,
            !UIAccessibility.isReduceMotionEnabled,
            let id = mostRecentPress, let track = tracks[id], track.zone == .keys, track.phase == .tap,
            let key = track.key, key.style == .character, case .action(.text(let text)) = key.command,
            text.count == 1, let target = layout.slot(id: key.id)?.cap
        else { return }
        let height: CGFloat = min(44, target.height + 5)
        let y = target.minY - height + 2
        guard y >= layout.bounds.minY else { return }
        let width = min(layout.bounds.width, max(target.width + 9, 38))
        let x = min(max(target.midX - width / 2, layout.bounds.minX), layout.bounds.maxX - width)
        pressPreview.frame = CGRect(x: x, y: y, width: width, height: height)
        pressPreview.text = key.title
        pressPreview.font = .systemFont(ofSize: 29, weight: UIAccessibility.isBoldTextEnabled ? .semibold : .regular)
        pressPreview.textColor = .label
        pressPreview.backgroundColor = .secondarySystemGroupedBackground
        pressPreview.isHidden = false
        bringSubviewToFront(pressPreview)
    }
}
