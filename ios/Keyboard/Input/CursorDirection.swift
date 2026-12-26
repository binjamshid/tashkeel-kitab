import CoreText
import Foundation

/// Resolve a visual drag from the nearest strong character on this line. UITextDocumentProxy
/// exposes context, not the host's actual line fragments or visual insertion point.
enum CursorDirection {
    static func isRTL(before: String?, after: String?, defaultRTL: Bool = true) -> Bool {
        func direction<S: Sequence>(in scalars: S) -> Bool? where S.Element == Unicode.Scalar {
            for scalar in scalars.prefix(KeyboardDocumentSnapshot.contextLimit) {
                if CharacterSet.newlines.contains(scalar) { return nil }
                if CharacterSet.decimalDigits.contains(scalar) { return false }
                guard CharacterSet.letters.contains(scalar),
                      !KeyboardArabicEditing.canAttachToPrevious(scalar) else { continue }
                // Arabic is overwhelmingly the common case. Avoid creating a line on every key.
                if KeyboardArabicEditing.isBase(scalar) { return true }
                if scalar.isASCII { return false }
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(scalar)))
                let runs = CTLineGetGlyphRuns(line) as? [CTRun]
                return runs?.first.map { CTRunGetStatus($0).contains(.rightToLeft) }
            }
            return nil
        }
        return direction(in: (before ?? "").unicodeScalars.reversed())
            ?? direction(in: (after ?? "").unicodeScalars)
            ?? defaultRTL
    }
}
