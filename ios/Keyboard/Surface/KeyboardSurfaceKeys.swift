import UIKit

enum KeyboardSurfaceAction: Equatable {
    case text(String)
    case mark(String)
    case space
    case delete
    case returnKey
    case confirmPending(revision: UInt64)
    case selectMode(VowelMode)
    case acceptCandidate(mode: VowelMode, revision: UInt64, variant: KeyboardCandidateVariant? = nil)
    case moveCursor(offset: Int, finishingPendingRevision: UInt64?)
    case cancel
    case dismissKeyboard
}

typealias KeyboardSurfaceCandidate = KeyboardInputCandidate

extension KeyboardInputCandidate {
    var id: String {
        switch variant {
        case .completion?: return "candidate.completion"
        case let .reading(index)?: return "candidate.alternative.\(index)"
        case nil: return "candidate.\(mode.rawValue)"
        }
    }

    func action(revision: UInt64) -> KeyboardSurfaceAction {
        .acceptCandidate(mode: mode, revision: revision, variant: variant)
    }

    func title(in strings: KeyboardSurfaceStrings) -> String {
        if isReading { return strings["candidate.alternative"] }
        if variant == .completion { return strings["candidate.complete"] }
        if mode == .literal { return strings["candidate.original"] }
        return strings["mode.\(mode.rawValue)"]
    }
}

struct KeyboardSurfaceSnapshot {
    var mode: VowelMode = .literal
    var revision: UInt64 = 0
    var hasPendingWord = false
    var candidates: [KeyboardSurfaceCandidate] = []

    var reviewChoices: [KeyboardSurfaceCandidate] {
        var ordered = candidates
        if mode != .literal, let preferred = ordered.firstIndex(where: { $0.mode == mode && $0.variant == nil }) {
            let choice = ordered.remove(at: preferred)
            ordered.insert(choice, at: 0)
        }
        var seen = Set<[UInt8]>()
        var ids = Set<String>()
        return ordered.filter {
            !$0.text.isEmpty && seen.insert(Array($0.text.utf8)).inserted && ids.insert($0.id).inserted
        }
    }

    var isUsingRawFallback: Bool {
        // A successful composition includes the preferred mode, even if its text equals the raw input.
        hasPendingWord && mode != .literal && candidates.count == 1 && candidates.first?.mode == .literal
    }
}

struct KeyboardSurfaceTraits {
    var needsInputModeSwitchKey = false
    var keyboardType: UIKeyboardType = .default
    var returnKeyType: UIReturnKeyType = .default
    var isReturnKeyEnabled = true
    var isLandscape = false
    var cursorDirection: UIUserInterfaceLayoutDirection = .rightToLeft
}

enum KeyboardSurfaceFeedback: String {
    case engineUnavailable
    case reducedSuggestions
    case invalidPrediction
    case inputTooLong
    case contextUnavailable
    case fieldRestricted
    case markUnavailable
    case editNotApplied
}

enum KeyboardSurfaceLayer: Equatable {
    case letters
    case numbers
    case symbols
    case emoji(Int)
    case arabicShift, latin, latinShift

    init(keyboardType: UIKeyboardType) {
        switch keyboardType {
        case .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad, .numbersAndPunctuation:
            self = .numbers
        default:
            self = .letters
        }
    }
}

enum KeyboardControlCommand: Equatable {
    case action(KeyboardSurfaceAction)
    case layer(KeyboardSurfaceLayer)
    case showModes
    case reviewCandidates(revision: UInt64, firstHiddenID: String)
    case globe
}

struct KeyboardControlSpec: Equatable {
    enum Style: Equatable {
        case character, function, hostAction, confirmation, strip
    }

    var id: String
    var accessibilityID: String? = nil
    var title = ""
    var symbol: String? = nil
    var accessory: String? = nil
    var label: String
    var hint: String? = nil
    var speechLanguage: String? = nil
    var command: KeyboardControlCommand
    var style: Style = .character
    var alternatives: [KeyboardControlSpec] = []
    var weight: CGFloat = 1
    var minimumWidth: CGFloat = 0
    var isEnabled = true
    var isSelected = false
    var reviewText: String? = nil
    var secondary: String? = nil
    var flickAction: KeyboardSurfaceAction? = nil

    var accessibilityIdentifier: String { "keyboard." + (accessibilityID ?? id) }
}

struct KeyboardSurfaceStrings {
    let bundle: Bundle

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    subscript(key: String) -> String {
        bundle.localizedString(forKey: key, value: nil, table: nil)
    }

    func candidateLabel(_ text: String, isPending: Bool, title: String) -> String {
        if isPending {
            return String(format: self["candidate.pending"], text)
        }
        return String(format: self["candidate.form"], title, text)
    }

    func returnLabel(_ type: UIReturnKeyType) -> String {
        let key: String
        switch type {
        case .default: key = "default"
        case .go: key = "go"
        case .google, .yahoo, .search: key = "search"
        case .join: key = "join"
        case .next: key = "next"
        case .route: key = "route"
        case .send: key = "send"
        case .done: key = "done"
        case .emergencyCall: key = "emergencyCall"
        case .continue: key = "continue"
        @unknown default: key = "default"
        }
        return self["return." + key]
    }
}

struct KeyboardSurfaceKeys {
    static let modes: [VowelMode] = [.full, .internalOnly, .endings, .literal]
    let strings: KeyboardSurfaceStrings

    func rows(
        layer: KeyboardSurfaceLayer, traits: KeyboardSurfaceTraits, snapshot: KeyboardSurfaceSnapshot
    ) -> [[KeyboardControlSpec]] {
        let mainRows: [[KeyboardControlSpec]]
        let phonePunctuation = [".", "،", "؟", "!", "’"].map {
            text($0, alternatives: numberAlternates($0))
        }
        switch layer {
        case .letters, .arabicShift, .latin, .latinShift:
            // Physical order, left to right, from the standard Arabic (non-PC) layout.
            mainRows = [
                letters("ضصثقفغعهخحج"),
                letters("شسيبلاتنمكة"),
                letters("ءظطذدزروى") + [deleteKey],
            ]
        case .numbers:
            let primary = traits.keyboardType == .asciiCapableNumberPad ? "1234567890" : "١٢٣٤٥٦٧٨٩٠"
            let secondary = primary == "1234567890" ? "١٢٣٤٥٦٧٨٩٠" : "1234567890"
            mainRows = [
                zip(primary, secondary).map { pair in
                    text(String(pair.0), alternatives: [text(String(pair.1))])
                },
                ["-", "/", ":", "؛", "(", ")", "$", "&", "@", "”"].map { value in
                    text(value, alternatives: numberAlternates(value))
                },
                [layerKey(.symbols, width: 47)] + phonePunctuation + [deleteKey],
            ]
        case .symbols:
            // Both numeral sets remain available by holding the corresponding symbol.
            let signs = ["[", "]", "{", "}", "#", "٪", "^", "*", "+", "="]
            mainRows = [
                signs.enumerated().map { index, sign in
                    let digit = (index + 1) % 10
                    return text(sign, alternatives: numberAlternates(sign) +
                        [text(String(digit)), text(String(Unicode.Scalar(0x0660 + digit)!))])
                },
                ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"].map {
                    text($0, alternatives: numberAlternates($0))
                },
                [layerKey(.numbers, width: 47)] + phonePunctuation + [deleteKey],
            ]
        case let .emoji(page):
            let group = Self.emojiPages[page % Self.emojiPages.count]
            mainRows = [
                group[0].map { text(String($0)) },
                group[1].map { text(String($0)) },
                group[2].map { text(String($0)) } + [deleteKey]
            ]
        }

        var bottom = [layerKey(layer == .letters ? .numbers : .letters, width: 44)]
        if traits.needsInputModeSwitchKey {
            bottom.append(KeyboardControlSpec(
                id: "key.globe", symbol: "globe", label: strings["key.globe"],
                hint: strings["hint.globe"], command: .globe, style: .function, weight: 0,
                minimumWidth: 44
            ))
        }
        if case let .emoji(page) = layer {
            bottom.append(emojiNavigation(page: page, forward: false))
        } else if traits.keyboardType == .URL || traits.keyboardType == .emailAddress {
            bottom.append(punctuationKey(for: traits.keyboardType))
        } else if !traits.needsInputModeSwitchKey {
            bottom.append(KeyboardControlSpec(
                id: "key.emoji", symbol: "face.smiling", label: strings["key.emoji"],
                command: .layer(.emoji(0)), style: .function, weight: 0, minimumWidth: 44
            ))
        }
        bottom.append(KeyboardControlSpec(
            id: "key.space", title: "ع", label: strings["key.space"], hint: strings["hint.space"],
            command: .action(.space), weight: 4, minimumWidth: 58
        ))
        if layer == .letters {
            var marks = mark("\u{064B}", name: "fathatan")
            marks.id = "key.marks"
            marks.style = .function
            marks.weight = 0
            marks.minimumWidth = 44
            marks.label = strings["key.marks"]
            marks.hint = strings["hint.marks"]
            marks.alternatives = [
                mark("\u{064B}", name: "fathatan"), mark("\u{064E}", name: "fatha"),
                mark("\u{064D}", name: "kasratan"), mark("\u{064C}", name: "dammatan"),
                mark("\u{0670}", name: "dagger"), text("ـ"),
                mark("\u{0652}", name: "sukun"), mark("\u{0650}", name: "kasra"),
                mark("\u{064F}", name: "damma"), mark("\u{0651}", name: "shadda"),
            ]
            bottom.append(marks)
        } else if case let .emoji(page) = layer {
            bottom.append(emojiNavigation(page: page, forward: true))
        }
        bottom.append(returnKey(traits: traits, snapshot: snapshot))
        return mainRows + [bottom]
    }

    // Unicode characters rendered by the system. No images, recents or tracking.
    private static let emojiPages = [
        ["😀😃😄😁😆🥹😂🤣😊", "😇🙂🙃😉😌😍🥰😘😋", "😎🥳🤩🤔🤗🫡🥲😭"],
        ["👍👎👏🙌🤝🙏💪👌✌️", "👋🫶🤲☝️🤞🫰🫵👀💯", "❤️🧡💛💚💙💜🤍🖤"],
        ["🌹🌷🌻🌸🌿🌱🌳🍀🌴", "🌙☀️⭐️✨🌈☁️🌧️❄️🌊", "🕊️🐈🐕🐦🐝🦋🐪🐎"],
        ["☕️🍵🍰🎂🍫🍓🍎🍉🍊", "🏡🕌🚗✈️🌍📚✍️📖📱", "🎉🎁🎈🏆✅❌💡🔥"]
    ]

    private func emojiNavigation(page: Int, forward: Bool) -> KeyboardControlSpec {
        let count = Self.emojiPages.count
        let next = (page + (forward ? 1 : count - 1)) % count
        return KeyboardControlSpec(
            id: forward ? "key.emoji.next" : "key.emoji.previous",
            symbol: forward ? "chevron.right" : "chevron.left",
            label: strings[forward ? "key.emoji.next" : "key.emoji.previous"],
            command: .layer(.emoji(next)), style: .function, weight: 0, minimumWidth: 44
        )
    }

    func strip(snapshot: KeyboardSurfaceSnapshot, localeDirection: UIUserInterfaceLayoutDirection, showMenu: Bool = false)
        -> [KeyboardControlSpec]
    {
        let unique = snapshot.reviewChoices
        var options: [KeyboardControlSpec]
        if unique.isEmpty {
            options = Self.modes.map { modeKey($0, current: snapshot.mode) }
        } else {
            // Reserve three slots for the preview, completion or a reading, and
            // the original. Review exposes every remaining choice at full size.
            var visible = Array(unique.prefix(1))
            if let extra = unique.dropFirst().first(where: { $0.variant == .completion })
                ?? unique.dropFirst().first(where: { $0.isReading }) {
                visible.append(extra)
            }
            if let original = unique.first(where: { $0.mode == .literal }), visible.first?.id != original.id {
                visible.append(original)
            }
            for candidate in unique where visible.count < 3 && !visible.contains(where: { $0.id == candidate.id }) {
                visible.append(candidate)
            }
            options = visible.enumerated().map { index, candidate in
                let isPrimary = index == 0 && (snapshot.hasPendingWord || candidate.mode == snapshot.mode)
                let keepOriginal = !snapshot.hasPendingWord && candidate.mode == .literal
                let hint = snapshot.hasPendingWord ? "hint.candidatePending" : "hint.candidateSelection"
                return KeyboardControlSpec(
                    id: candidate.id, title: candidate.text,
                    accessory: isPrimary ? "checkmark.circle.fill" : (candidate.isReading ? "arrow.triangle.branch" : nil),
                    label: strings.candidateLabel(
                        candidate.text, isPending: index == 0 && snapshot.hasPendingWord,
                        title: candidate.title(in: strings)),
                    hint: strings[keepOriginal ? "hint.keepOriginal" : hint],
                    command: .action(candidate.action(revision: snapshot.revision)),
                    style: .strip, weight: isPrimary ? 1.7 : 1, isSelected: isPrimary,
                    reviewText: candidate.text
                )
            }
            let hidden = unique.filter { choice in !visible.contains { $0.id == choice.id } }
            if let first = hidden.first(where: { $0.isReading }) ?? hidden.first {
                options.append(KeyboardControlSpec(
                    id: "candidate.more", symbol: "ellipsis.circle", label: strings["review.more"],
                    command: .reviewCandidates(revision: snapshot.revision, firstHiddenID: first.id),
                    style: .strip, weight: 0, minimumWidth: 44
                ))
            }
        }

        let showsCurrentMode = !unique.isEmpty
        let currentMode = strings["mode.\(snapshot.mode.rawValue)"]
        let modeControl = KeyboardControlSpec(
            id: "mode.menu", title: showsCurrentMode ? currentMode : "",
            symbol: showsCurrentMode ? nil : "ellipsis.circle",
            accessory: showsCurrentMode ? "chevron.down" : nil,
            label: String(format: strings["mode.menuValue"], currentMode),
            hint: strings["hint.modeMenu"], command: .showModes, style: .strip, weight: 0,
            minimumWidth: showsCurrentMode ? 65 : 43
        )
        let choices = (showsCurrentMode || showMenu) ? options + [modeControl] : options
        return localeDirection == .rightToLeft ? Array(choices.reversed()) : choices
    }

    func modeKey(_ mode: VowelMode, current: VowelMode) -> KeyboardControlSpec {
        let title = strings["mode.\(mode.rawValue)"]
        return KeyboardControlSpec(
            id: "mode.\(mode.rawValue)", title: title,
            accessory: mode == current ? "checkmark" : nil, label: title,
            hint: strings["hint.mode.\(mode.rawValue)"], command: .action(.selectMode(mode)), style: .strip,
            isSelected: mode == current
        )
    }

    func letters(_ values: String) -> [KeyboardControlSpec] {
        let holds = [
            "ا": "أإآ", "و": "ؤ", "ي": "ئى", "ه": "ة", "ة": "ه",
            "ى": "يئ", "ء": "أإؤئآ", "د": "ذ", "ت": "ة",
        ]
        return values.map { value in
            let character = String(value)
            guard let variants = holds[character] else { return text(character) }
            return text(character, alternatives: [text(character)] + variants.map { text(String($0)) })
        }
    }

    func text(_ value: String, alternatives: [KeyboardControlSpec] = []) -> KeyboardControlSpec {
        let scalarID = value.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
        let names = [
            "ـ": "tatweel", "،": "arabicComma", "؛": "arabicSemicolon", "؟": "arabicQuestion",
            ".": "period", "/": "slash", "@": "at",
        ]
        let label = names[value].map { strings["key." + $0] } ?? value
        let arabic = value.unicodeScalars.allSatisfy { (0x0621...0x064A).contains($0.value) }
        return KeyboardControlSpec(
            id: "key.text.\(scalarID)", title: value, label: label,
            hint: alternatives.isEmpty ? nil : strings["hint.alternates"],
            speechLanguage: arabic && value != "ـ" ? "ar" : nil,
            command: .action(.text(value)), alternatives: alternatives
        )
    }

    func mark(_ value: String, name: String) -> KeyboardControlSpec {
        KeyboardControlSpec(
            id: "key.mark.\(name)", title: "◌" + value, label: strings["mark." + name],
            command: .action(.mark(value))
        )
    }

    private func punctuationKey(for type: UIKeyboardType) -> KeyboardControlSpec {
        let values: [String]
        switch type {
        case .URL: values = [".", "/", ":", "-", "_", "؟", "،", "؛", "@"]
        case .emailAddress: values = ["@", ".", "_", "-", "+", "،", "؛", "؟"]
        default: values = ["،", "؟", "؛", ".", "!", ":", "-", "…", "@", "/"]
        }
        var key = text(values[0], alternatives: values.dropFirst().map { text($0) })
        key.id = "key.punctuation"
        key.style = .function
        key.weight = 0
        key.minimumWidth = 44
        return key
    }

    func numberAlternates(_ value: String) -> [KeyboardControlSpec] {
        let values: [String: [String]] = [
            "ر.ع.": ["$", "€", "£", "¥", "﷼"], "$": ["ر.ع.", "€", "£", "¥", "﷼"],
            "٪": ["%"], "~": ["`"], "”": ["\"", "“", "«", "»"], "•": ["·", "°"],
            "«": ["»", "\""], ".": ["٫", "…", ".com"], "،": [",", "٬"],
            "؛": [";"], "؟": ["?"], "’": ["'", "‘"], "\"": ["”", "“", "«", "»"],
            "-": ["–", "—", "_"], "/": ["\\", "|"],
        ]
        return values[value, default: []].map { text($0) }
    }

    func layerKey(_ target: KeyboardSurfaceLayer, width: CGFloat) -> KeyboardControlSpec {
        let title: String
        let name: String
        switch target {
        case .letters, .arabicShift: (title, name) = ("أبج", "letters")
        case .latin, .latinShift: (title, name) = ("abc", "latin")
        case .numbers: (title, name) = ("١٢٣", "numbers")
        case .symbols: (title, name) = ("#+=", "symbols")
        case .emoji: (title, name) = ("☺", "emoji")
        }
        return KeyboardControlSpec(
            id: "key.layer.\(name)", title: title, label: strings["layer." + name],
            command: .layer(target), style: .function, weight: 0, minimumWidth: width
        )
    }

    var deleteKey: KeyboardControlSpec {
        KeyboardControlSpec(
            id: "key.delete", symbol: "delete.right", label: strings["key.delete"],
            hint: strings["hint.delete"], command: .action(.delete), style: .function, weight: 0.2,
            minimumWidth: 44
        )
    }

    func returnKey(traits: KeyboardSurfaceTraits, snapshot: KeyboardSurfaceSnapshot)
        -> KeyboardControlSpec
    {
        if snapshot.hasPendingWord {
            return KeyboardControlSpec(
                id: "key.return", accessibilityID: "key.confirm", symbol: "checkmark", label: strings["key.confirm"],
                command: .action(.confirmPending(revision: snapshot.revision)), style: .confirmation,
                weight: 1.1, minimumWidth: 64
            )
        }
        let label = strings.returnLabel(traits.returnKeyType)
        return KeyboardControlSpec(
            id: "key.return", title: traits.returnKeyType == .default ? "" : label,
            symbol: traits.returnKeyType == .default ? "return.right" : nil, label: label,
            command: .action(.returnKey), style: .hostAction, weight: 1.1, minimumWidth: 64,
            isEnabled: traits.isReturnKeyEnabled
        )
    }
}
