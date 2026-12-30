import Foundation

enum KeyboardArabicEditing {
    // Keep the base alphabet and mark repertoire aligned with scripts/build_font.py.
    private static let bases = Set("ابتثجحخدذرزسشصضطظعغفقكلمنهوىيءآأؤإئة".unicodeScalars)

    static let tatweel: Unicode.Scalar = "\u{0640}"
    private static let fatha: Unicode.Scalar = "\u{064e}"
    private static let shadda: Unicode.Scalar = "\u{0651}"
    private static let sukun: Unicode.Scalar = "\u{0652}"
    private static let dagger: Unicode.Scalar = "\u{0670}"

    struct Letter {
        let base: Unicode.Scalar
        var marks: [Unicode.Scalar] = []

        var text: String {
            String(base) + String(String.UnicodeScalarView(marks))
        }
    }

    static func isBase(_ scalar: Unicode.Scalar) -> Bool {
        bases.contains(scalar)
    }

    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        (0x064B...0x0652).contains(scalar.value) || scalar == dagger
    }

    static func isWordBoundary(_ scalar: Unicode.Scalar) -> Bool {
        guard !(0x1F3FB...0x1F3FF).contains(scalar.value) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
            || CharacterSet.punctuationCharacters.contains(scalar)
            || CharacterSet.decimalDigits.contains(scalar)
            || CharacterSet.symbols.contains(scalar)
    }

    static func canAttachToPrevious(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark, .format:
            return true
        default:
            return (0x1F3FB...0x1F3FF).contains(scalar.value)
        }
    }

    static func singleScalar(in text: String) -> Unicode.Scalar? {
        var iterator = text.unicodeScalars.makeIterator()
        guard let scalar = iterator.next(), iterator.next() == nil else { return nil }
        return scalar
    }

    static func letters(in text: String) -> [Letter]? {
        var letters: [Letter] = []
        for scalar in text.unicodeScalars {
            if isBase(scalar) {
                letters.append(Letter(base: scalar))
            } else if isMark(scalar), let last = letters.indices.last {
                letters[last].marks.append(scalar)
            } else {
                return nil
            }
        }
        return letters.isEmpty ? nil : letters
    }

    static func applying(_ mark: Unicode.Scalar, to marks: [Unicode.Scalar]) -> [Unicode.Scalar] {
        if marks.contains(mark) {
            return marks.filter { $0 != mark }
        }
        return marks.filter { compatible($0, mark) } + [mark]
    }

    static func validInferredMarks(_ marks: [Unicode.Scalar]) -> Bool {
        guard marks.count <= 3 else { return false }
        var accepted: [Unicode.Scalar] = []
        for mark in marks {
            let next = applying(mark, to: accepted)
            guard next.count == accepted.count + 1 else { return false }
            accepted = next
        }
        return true
    }

    private static func compatible(_ existing: Unicode.Scalar, _ added: Unicode.Scalar) -> Bool {
        if existing == shadda || added == shadda {
            return existing != sukun && added != sukun
        }
        if existing == dagger || added == dagger {
            return existing == fatha || added == fatha
        }
        return false
    }

    static func precedingWords(in snapshot: KeyboardDocumentSnapshot) -> [String] {
        guard let before = snapshot.before else { return [] }
        let scalars = Array(before.unicodeScalars)
        var end = scalars.count
        var words: [String] = []
        let space: Unicode.Scalar = " "

        while words.count < 2, end > 0, scalars[end - 1] == space {
            while end > 0, scalars[end - 1] == space { end -= 1 }
            var start = end
            while start > 0, isBase(scalars[start - 1]) || isMark(scalars[start - 1]) {
                start -= 1
            }
            guard start < end else { break }
            guard start > 0 ? isWordBoundary(scalars[start - 1]) : !snapshot.beforeWasTruncated else {
                break
            }
            let word = String(String.UnicodeScalarView(scalars[start..<end]))
            guard let letters = letters(in: word),
                  letters.allSatisfy({ validInferredMarks($0.marks) }) else { break }
            words.append(word)
            end = start
        }
        return Array(words.reversed())
    }

    static func completeSelection(_ source: String, in snapshot: KeyboardDocumentSnapshot) -> Bool {
        guard let before = snapshot.before, let after = snapshot.after,
              !before.isEmpty || !snapshot.beforeWasTruncated,
              !after.isEmpty || !snapshot.afterWasTruncated,
              let first = source.unicodeScalars.first, let last = source.unicodeScalars.last,
              hasSelectionGraphemeBoundaries(before: before, source: source, after: after) else {
            return false
        }

        if let previous = before.unicodeScalars.last {
            guard previous.properties.generalCategory != .format,
                  isWordBoundary(first) || isWordBoundary(previous) else { return false }
        }
        if let following = after.unicodeScalars.first {
            guard !canAttachToPrevious(following),
                  isWordBoundary(last) || isWordBoundary(following) else { return false }
        }

        var hasArabicLetter = false
        var inWord = false, needsLetter = false
        for character in source {
            if let unit = letters(in: String(character)), unit.count == 1 {
                hasArabicLetter = true
                inWord = true
                needsLetter = false
            } else if inWord && character == "ـ" {
                // A complete selection may include a kashida between bases.
                // A live composition still flushes at a joining control.
                needsLetter = true
            } else {
                guard !needsLetter, character.unicodeScalars.allSatisfy(isWordBoundary) else { return false }
                inWord = false
            }
        }
        return hasArabicLetter && !needsLetter
    }

    private static func hasSelectionGraphemeBoundaries(before: String, source: String, after: String) -> Bool {
        // The snapshot already bounds both contexts and the selected text.
        let joined = before + source + after
        let selectionStart = joined.utf8.index(joined.utf8.startIndex, offsetBy: before.utf8.count)
        let selectionEnd = joined.utf8.index(selectionStart, offsetBy: source.utf8.count)
        return joined.indices.contains(selectionStart)
            && (selectionEnd == joined.endIndex || joined.indices.contains(selectionEnd))
    }

    // Validate before removing context. A compatible missing mark may follow an
    // explicit mark, but its carrier, scalar order and all separators are fixed.
    static func validSelectionForm(_ form: String, source: String) -> Bool {
        guard keyboardTextFits(form, utf16Limit: source.utf16.count * 4) else {
            return false
        }
        var output = form.makeIterator()
        for character in source {
            let original = String(character)
            guard let next = output.next() else { return false }
            let replacement = String(next)
            if keyboardTextEquals(original, replacement) { continue }
            guard let originalLetter = letters(in: original)?.first,
                  let replacementLetters = letters(in: replacement),
                  replacementLetters.count == 1,
                  let predictedLetter = replacementLetters.first,
                  originalLetter.base == predictedLetter.base,
                  predictedLetter.marks.starts(with: originalLetter.marks),
                  validInferredMarks(predictedLetter.marks) else { return false }
        }
        return output.next() == nil
    }

    // The engine returns alternatives for the last word only. Replace it by
    // location, retaining the chosen full form of earlier selected occurrences.
    static func replacingLastWord(in full: String, source: String, with alternative: String) -> String? {
        guard keyboardTextFits(alternative, utf16Limit: source.utf16.count * 4),
              letters(in: alternative) != nil else { return nil }
        let scalars = full.unicodeScalars
        var end = scalars.endIndex
        while end > scalars.startIndex, isWordBoundary(scalars[scalars.index(before: end)]) {
            end = scalars.index(before: end)
        }
        var start = end
        while start > scalars.startIndex, !isWordBoundary(scalars[scalars.index(before: start)]) {
            start = scalars.index(before: start)
        }
        guard start != end else { return nil }
        let result = String(scalars[..<start]) + alternative + String(scalars[end...])
        return validSelectionForm(result, source: source) ? result : nil
    }
}

struct KeyboardPendingWord {
    static let baseLimit = 48
    static let utf16Limit = 144

    private struct Letter {
        let base: Unicode.Scalar
        // nil is untouched. An empty explicit array is a deliberately bare base.
        var explicitMarks: [Unicode.Scalar]?
        // Removing one of a pair must not let completion add it straight back.
        var removedMarks: Set<Unicode.Scalar> = []

        var rawText: String {
            KeyboardArabicEditing.Letter(base: base, marks: explicitMarks ?? []).text
        }
    }

    private enum Edit {
        case letter
        case marks(previous: Letter)
    }

    private var letters: [Letter] = []
    private var history: [Edit] = []

    var raw: String { letters.map(\.rawText).joined() }
    var isEmpty: Bool { letters.isEmpty }

    var fits: Bool {
        letters.count <= Self.baseLimit && keyboardTextFits(raw, utf16Limit: Self.utf16Limit)
    }

    mutating func append(_ base: Unicode.Scalar) {
        letters.append(Letter(base: base))
        history.append(.letter)
    }

    mutating func applyMark(_ mark: Unicode.Scalar) -> Bool {
        guard let index = letters.indices.last else { return false }
        let previous = letters[index].explicitMarks
        let replacement = KeyboardArabicEditing.applying(mark, to: previous ?? [])
        guard replacement.count <= 3 else { return false }
        history.append(.marks(previous: letters[index]))
        if previous?.contains(mark) == true {
            letters[index].removedMarks.insert(mark)
        } else {
            letters[index].removedMarks.remove(mark)
        }
        letters[index].explicitMarks = replacement
        return true
    }

    mutating func undo() {
        guard let edit = history.popLast() else { return }
        switch edit {
        case .letter:
            letters.removeLast()
        case let .marks(previous):
            letters[letters.count - 1] = previous
        }
    }

    func overlay(on prediction: [KeyboardArabicEditing.Letter]) -> String? {
        guard prediction.count == letters.count else { return nil }
        var output = ""
        for (raw, inferred) in zip(letters, prediction) {
            guard raw.base == inferred.base, KeyboardArabicEditing.validInferredMarks(inferred.marks),
                  inferred.marks.starts(with: raw.explicitMarks ?? []) else { return nil }
            output.unicodeScalars.append(raw.base)
            if raw.explicitMarks?.isEmpty != true {
                output.unicodeScalars.append(contentsOf: inferred.marks.filter { !raw.removedMarks.contains($0) })
            }
        }
        return output
    }
}
