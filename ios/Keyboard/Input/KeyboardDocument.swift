import Foundation

@MainActor
protocol KeyboardDocumentProxy: AnyObject {
    func read() -> KeyboardDocumentSnapshot
    func insertText(_ text: String)
    func deleteBackward()
    func adjustTextPosition(byCharacterOffset offset: Int)
}

struct KeyboardInputTraits: Equatable {
    var autocorrectionDisabled = false
    var restrictedKeyboard = false
    var enablesReturnKeyAutomatically = false

    var allowsComposition: Bool {
        !autocorrectionDisabled && !restrictedKeyboard
    }
}

struct KeyboardDocumentSnapshot {
    static let contextLimit = 96
    static let selectionLimit = 512

    let documentID: UUID?
    let traits: KeyboardInputTraits
    let hasText: Bool
    let before: String?
    let after: String?
    let beforeWasTruncated: Bool
    let afterWasTruncated: Bool
    let selection: Selection

    enum Selection {
        case none
        case text(String)
        case tooLong(SelectionFingerprint?)

        var exists: Bool {
            if case .none = self { return false }
            return true
        }

        func matches(_ other: Selection) -> Bool {
            switch (self, other) {
            case (.none, .none):
                return true
            case let (.text(left), .text(right)):
                return keyboardTextEquals(left, right)
            case let (.tooLong(left?), .tooLong(right?)):
                return left == right
            default:
                return false
            }
        }
    }

    struct SelectionFingerprint: Equatable {
        private static let byteLimit = 16 * 1024
        private let byteCount: Int
        private let digest: Int

        fileprivate init?(_ text: String) {
            var count = 0
            var hasher = Hasher()
            for byte in text.utf8 {
                // A partial fingerprint cannot authorize replacement or deletion.
                guard count < Self.byteLimit else { return nil }
                hasher.combine(byte)
                count += 1
            }
            byteCount = count
            digest = hasher.finalize()
        }
    }

    init(
        documentID: UUID?,
        hasText: Bool,
        before: String?,
        after: String?,
        selectedText: String? = nil,
        traits: KeyboardInputTraits = KeyboardInputTraits()
    ) {
        self.documentID = documentID
        self.traits = traits
        self.hasText = hasText

        let left = before.map { KeyboardContextWindow($0, fromEnd: true) }
        let right = after.map { KeyboardContextWindow($0, fromEnd: false) }
        self.before = left?.text
        self.after = right?.text
        beforeWasTruncated = left?.truncated ?? false
        afterWasTruncated = right?.truncated ?? false

        if let selectedText, !selectedText.isEmpty {
            selection = keyboardTextFits(selectedText, utf16Limit: Self.selectionLimit)
                ? .text(selectedText)
                : .tooLong(SelectionFingerprint(selectedText))
        } else {
            selection = .none
        }
    }

    func matches(_ other: Self) -> Bool {
        documentID == other.documentID
            && traits == other.traits
            && hasText == other.hasText
            && beforeWasTruncated == other.beforeWasTruncated
            && afterWasTruncated == other.afterWasTruncated
            && keyboardTextEquals(before, other.before)
            && keyboardTextEquals(after, other.after)
            && selection.matches(other.selection)
    }
}

struct KeyboardContextWindow {
    let text: String
    let truncated: Bool

    init(_ value: String, fromEnd: Bool) {
        let limit = KeyboardDocumentSnapshot.contextLimit
        let scalars = value.unicodeScalars
        if fromEnd {
            let edge = Self.take(scalars.reversed(), limit: limit)
            truncated = edge.truncated
            let window = String(String.UnicodeScalarView(edge.scalars.reversed()))
            if truncated {
                // The initial fragment can change grapheme segmentation, including
                // inside a ZWJ or regional-indicator run. Resume at an observed
                // character boundary before a scalar with no such lookbehind rule.
                let complete = window.dropFirst().drop(while: { character in
                    guard let first = character.unicodeScalars.first else { return true }
                    return first.value >= 0x80 && !KeyboardArabicEditing.isBase(first)
                })
                text = String(complete)
            } else {
                text = window
            }
        } else {
            let edge = Self.take(scalars, limit: limit)
            truncated = edge.truncated
            let window = String(String.UnicodeScalarView(edge.scalars))
            text = truncated ? String(window.dropLast()) : window
        }
    }

    private static func take<S: Sequence>(_ scalars: S, limit: Int)
        -> (scalars: [Unicode.Scalar], truncated: Bool)
    where S.Element == Unicode.Scalar {
        var remaining = limit
        var result: [Unicode.Scalar] = []
        for scalar in scalars {
            remaining -= scalar.value > 0xFFFF ? 2 : 1
            if remaining < 0 { return (result, true) }
            result.append(scalar)
        }
        return (result, false)
    }
}

func keyboardTextFits(_ text: String, utf16Limit: Int) -> Bool {
    var remaining = utf16Limit
    for scalar in text.unicodeScalars {
        remaining -= scalar.value > 0xFFFF ? 2 : 1
        if remaining < 0 { return false }
    }
    return true
}

func keyboardTextEquals(_ left: String?, _ right: String?) -> Bool {
    switch (left, right) {
    case (nil, nil):
        return true
    case let (.some(left), .some(right)):
        return left.utf8.elementsEqual(right.utf8)
    default:
        return false
    }
}
