import UIKit

@MainActor
final class KeyboardSurfaceButton: UIButton {
    private let cap = UIView()
    private let glyph = UILabel()
    private let symbolView = UIImageView()
    private let accessoryView = UIImageView()
    private var spec: KeyboardControlSpec?
    private var capFrame: CGRect = .zero
    private var isWide = false
    private var isPopup = false
    private var isTracked = false

    var onActivate: (() -> Bool)?
    var blocksNativeActions = false

    override var isHighlighted: Bool {
        didSet { applyColors() }
    }

    init() {
        super.init(frame: .zero)
        isAccessibilityElement = true
        semanticContentAttribute = .forceLeftToRight
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self,
                                 UITraitPreferredContentSizeCategory.self]) { (button: KeyboardSurfaceButton, _) in
            button.setNeedsLayout()
        }
        cap.isUserInteractionEnabled = false
        cap.isAccessibilityElement = false
        addSubview(cap)
        glyph.textAlignment = .center
        glyph.baselineAdjustment = .alignCenters
        glyph.adjustsFontSizeToFitWidth = true
        glyph.minimumScaleFactor = 0.55
        glyph.allowsDefaultTighteningForTruncation = false
        symbolView.contentMode = .center
        accessoryView.contentMode = .center
        for item in [glyph, symbolView, accessoryView] {
            item.isAccessibilityElement = false
            cap.addSubview(item)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use init()") }

    override func accessibilityActivate() -> Bool {
        guard !blocksNativeActions else { return false }
        if let onActivate { return onActivate() }
        return super.accessibilityActivate()
    }

    override func sendAction(_ action: Selector, to target: Any?, for event: UIEvent?) {
        guard !blocksNativeActions else { return }
        super.sendAction(action, to: target, for: event)
    }

    @discardableResult
    func configure(
        _ next: KeyboardControlSpec, target: CGRect, capFrame: CGRect, wide: Bool,
        isPopup: Bool = false, onActivate: (() -> Bool)? = nil
    ) -> Bool {
        let localCapFrame = capFrame.offsetBy(dx: -target.minX, dy: -target.minY)
        let needsLayout = frame != target || self.capFrame != localCapFrame || isWide != wide || self.isPopup != isPopup
        if frame != target { frame = target }
        self.capFrame = localCapFrame
        isWide = wide
        self.isPopup = isPopup
        self.onActivate = onActivate
        let specChanged = spec != next || spec?.title.utf8.elementsEqual(next.title.utf8) == false
        spec = next
        if specChanged {
            isEnabled = next.isEnabled
            isAccessibilityElement = true
            accessibilityIdentifier = next.accessibilityIdentifier
            accessibilityLabel = next.label
            accessibilityHint = next.hint
            accessibilityLanguage = next.speechLanguage
            var traits: UIAccessibilityTraits = next.style == .strip ? .button : [.button, .keyboardKey]
            if next.isSelected { traits.insert(.selected) }
            if !next.isEnabled { traits.insert(.notEnabled) }
            accessibilityTraits = traits
            glyph.text = next.title
        }
        if specChanged || needsLayout {
            setNeedsLayout()
        }
        return specChanged
    }

    func setTrackpadActive(_ active: Bool) {
        guard spec?.style != .strip else { return }
        let alpha: CGFloat = active ? 0 : 1
        if glyph.alpha != alpha {
            glyph.alpha = alpha
            symbolView.alpha = alpha
            accessoryView.alpha = alpha
        }
    }

    func setTracked(_ pressed: Bool) {
        guard isTracked != pressed else { return }
        isTracked = pressed
        applyColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let spec else { return }
        cap.frame = capFrame
        let width = cap.bounds.width
        let height = cap.bounds.height
        let isStrip = spec.style == .strip
        let isCandidate = spec.reviewText != nil
        let languageMarker = spec.id == "key.space"
        let isEmoji = spec.title.unicodeScalars.first?.properties.isEmojiPresentation == true
        let isSmallLabel = spec.style == .hostAction || spec.id.hasPrefix("key.layer.") || spec.id == "key.space"
        let isMode = spec.id.hasPrefix("mode.") && !spec.title.isEmpty
        let fontSize: CGFloat
        if languageMarker {
            fontSize = 13
        } else if isCandidate {
            fontSize = isWide ? 22 : 18
        } else if isMode {
            fontSize = isWide ? 17 : 15
        } else if isSmallLabel {
            fontSize = isWide ? 19 : 17
        } else {
            fontSize = isWide ? 26 : (isEmoji ? 24 : (height < 38 ? 19 : 21))
        }

        let weight: UIFont.Weight = UIAccessibility.isBoldTextEnabled || spec.isSelected ? .semibold : .regular
        let font = UIFont.systemFont(ofSize: fontSize, weight: weight)
        glyph.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: font, maximumPointSize: min(isCandidate ? fontSize + 9 : fontSize + 6, max(fontSize, height - 4)),
            compatibleWith: traitCollection
        )
        glyph.textAlignment = .center
        glyph.lineBreakMode = isCandidate ? .byTruncatingHead : .byClipping
        glyph.adjustsFontSizeToFitWidth = !isCandidate
        glyph.semanticContentAttribute = isCandidate ? .forceRightToLeft : .unspecified

        let symbolSize = min(isWide ? 23 : 20, height * 0.58, width * 0.64)
        let config = UIImage.SymbolConfiguration(pointSize: max(1, symbolSize), weight: .medium)
        symbolView.image = spec.symbol.flatMap { UIImage(systemName: $0, withConfiguration: config) }
        symbolView.frame = cap.bounds
        let accessorySize: CGFloat = isCandidate ? 12 : 10
        let accessoryWidth: CGFloat = spec.accessory == nil ? 0 : accessorySize + 3
        accessoryView.image = spec.accessory.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: accessorySize, weight: .semibold))
        }

        let horizontalInset: CGFloat = isStrip ? 4 : 2
        let textWidth = max(0, width - 2 * horizontalInset - accessoryWidth)
        let measuredWidth = min(textWidth, glyph.intrinsicContentSize.width)
        let groupWidth = measuredWidth + accessoryWidth
        let start = max(horizontalInset, (width - groupWidth) / 2)
        glyph.frame = CGRect(x: start, y: 0, width: measuredWidth, height: height)
        accessoryView.frame = CGRect(x: start + measuredWidth, y: 0, width: accessoryWidth, height: height)
        if languageMarker {
            let markerHeight = min(height, ceil(glyph.font.lineHeight))
            glyph.frame = CGRect(x: max(0, width - measuredWidth - 6), y: max(0, height - markerHeight - 1),
                                 width: measuredWidth, height: markerHeight)
        }
        cap.layer.cornerCurve = .continuous
        cap.layer.cornerRadius = isStrip ? 7 : (height < 38 ? 6 : 9)
        applyColors()
    }

    private func applyColors() {
        guard let spec else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        let contrast = traitCollection.accessibilityContrast == .high
        let down = isTracked || isHighlighted
        let isStrip = spec.style == .strip
        let shade: CGFloat = dark ? 68.0 / 255 : 1
        let accent = UIColor.systemBlue.resolvedColor(with: traitCollection)

        let usesAccent =
            spec.style == .confirmation
            || (spec.style == .hostAction && spec.isEnabled && !spec.title.isEmpty)
        if usesAccent {
            cap.backgroundColor = down ? accent.withAlphaComponent(0.76) : accent
        } else if isStrip && !isPopup {
            cap.backgroundColor = down ? UIColor.label.withAlphaComponent(0.12) : .clear
        } else if isPopup {
            cap.backgroundColor = down ? UIColor.label.withAlphaComponent(0.16) : .clear
        } else {
            let pressedShade: CGFloat = dark ? 0.57 : 0.88
            cap.backgroundColor = UIColor(white: down ? pressedShade : shade, alpha: 1)
        }

        let showsEdge = !isPopup && !isStrip
        cap.layer.borderWidth = showsEdge && contrast ? 1 : 0
        cap.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.45).cgColor
        let foreground: UIColor
        if !spec.isEnabled {
            foreground = .tertiaryLabel
        } else {
            foreground = usesAccent ? .white : .label
        }
        glyph.textColor = spec.id == "key.space" ? .tertiaryLabel : foreground
        symbolView.tintColor = foreground
        accessoryView.tintColor = isStrip ? .secondaryLabel : foreground
    }
}
