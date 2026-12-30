import SwiftUI
import UIKit

/// An immutable observation of the native editor, including any in-progress IME input.
struct PassageSnapshot {
    let revision: UInt64
    let text: String
    let hasMarkedText: Bool
}

@MainActor
final class PassageSource: ObservableObject {
    @Published private(set) var snapshot = PassageSnapshot(revision: 0, text: "", hasMarkedText: false)
    @Published private(set) var isEditing = false
    private weak var editor: UITextView?
    private(set) var selection = NSRange(location: 0, length: 0)

    func beginEditing(_ view: UITextView) {
        trackEditor(view)
        observe(view)
    }

    func endEditing(_ view: UITextView) {
        guard editor === view else { return }
        observe(view)
        isEditing = false
    }

    func dismissKeyboard() {
        editor?.resignFirstResponder()
    }

    func observe(_ view: UITextView) {
        if editor !== view {
            guard view.isFirstResponder else { return }
            trackEditor(view)
        }
        selection = view.selectedRange
        let text = view.text ?? ""
        let hasMarkedText = view.markedTextRange != nil
        guard hasMarkedText != snapshot.hasMarkedText || !text.utf8.elementsEqual(snapshot.text.utf8) else { return }
        snapshot = PassageSnapshot(revision: snapshot.revision + 1, text: text, hasMarkedText: hasMarkedText)
    }

    func observeSelectionChange(_ view: UITextView) {
        if editor === view { selection = view.selectedRange }
        guard (view.markedTextRange != nil) != snapshot.hasMarkedText else { return }
        observe(view)
    }

    func canCopy(revision: UInt64) -> Bool {
        if let editor {
            observe(editor)
        } else if isEditing {
            return false
        }
        return revision == snapshot.revision && !snapshot.hasMarkedText
    }

    private func trackEditor(_ view: UITextView) {
        // SwiftUI may make extra views during layout. Only UIKit editing events identify the active field.
        editor = view
        if !isEditing { isEditing = true }
    }
}

@MainActor
struct PassageEditor: UIViewRepresentable {
    let source: PassageSource

    func makeCoordinator() -> Coordinator {
        Coordinator(source: source)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = MarkedTextView(usingTextLayoutManager: true)
        if !source.snapshot.text.isEmpty { view.restoreFrom = source }
        view.font = .preferredFont(forTextStyle: .title3)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.backgroundColor = .clear
        view.textAlignment = .natural
        view.textContainerInset = UIEdgeInsets(top: 13, left: 12, bottom: 13, right: 12)
        view.textContainer.lineFragmentPadding = 0
        view.autocorrectionType = .yes
        view.accessibilityIdentifier = "tashkeel.editor"
        view.accessibilityLabel = String(localized: "writing.source")
        view.accessibilityHint = String(localized: "writing.editor.hint")
        view.delegate = context.coordinator
        view.markedTextDidChange = { [weak source, weak view] in
            if let view { source?.observe(view) }
        }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        // UIKit owns editing, selection and marked text for the lifetime of this field.
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        private let source: PassageSource

        init(source: PassageSource) {
            self.source = source
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            source.beginEditing(textView)
        }

        func textViewDidChange(_ textView: UITextView) {
            source.observe(textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            source.observeSelectionChange(textView)
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            source.endEditing(textView)
        }
    }

    @MainActor
    private final class MarkedTextView: UITextView {
        var markedTextDidChange: (@MainActor () -> Void)?
        weak var restoreFrom: PassageSource?

        // SwiftUI also creates sizing and snapshot views. Setting a book's
        // worth of text during makeUIView shapes the entire paragraph at
        // zero width. Restore only once, after the real view has a viewport.
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil && restoreFrom != nil { setNeedsLayout() }
        }

        override func layoutSubviews() {
            if window != nil && bounds.width > textContainerInset.left + textContainerInset.right && bounds.height > 0 {
                restoreIfNeeded()
            }
            super.layoutSubviews()
        }

        override func becomeFirstResponder() -> Bool {
            restoreIfNeeded()
            return super.becomeFirstResponder()
        }

        private func restoreIfNeeded() {
            guard let source = restoreFrom else { return }
            restoreFrom = nil
            guard !hasText, markedTextRange == nil else { return }
            let snapshot = source.snapshot
            let range = source.selection
            text = snapshot.text
            if range.location != NSNotFound, range.location <= snapshot.text.utf16.count,
               range.length <= snapshot.text.utf16.count - range.location {
                selectedRange = range
            }
        }

        override func setMarkedText(_ markedText: String?, selectedRange: NSRange) {
            super.setMarkedText(markedText, selectedRange: selectedRange)
            markedTextDidChange?()
        }

        override func unmarkText() {
            super.unmarkText()
            markedTextDidChange?()
        }
    }
}
