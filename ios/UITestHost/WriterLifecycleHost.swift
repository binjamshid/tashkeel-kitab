#if DEBUG && targetEnvironment(simulator)
import CoreText
import SwiftUI
import UIKit

/// Drive the normal editor through its current first responder. These
/// controls do not supply a substitute reader, a delay, or a test preview.
struct WriterLifecycleHost: View {
    @State private var enlarged = false
    @Environment(\.locale) private var initialLocale

    private var arabic: Bool { (initialLocale.language.languageCode?.identifier == "ar") != enlarged }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                action("fixture.writer.long", "doc.text", "long", 0)
                action("fixture.writer.short", "textformat", "short", 1)
                action("fixture.writer.paste", "doc.on.clipboard", "paste", 2)
                Button { enlarged.toggle() } label: {
                    Image(systemName: "globe").frame(width: 48, height: 44)
                }
                .accessibilityLabel("fixture.writer.switch")
                .accessibilityIdentifier("fixture.writer.switch")
            }
            NavigationStack { WritingView() }
                .dynamicTypeSize(enlarged ? .accessibility1 : .large)
        }
        .environment(\.locale, Locale(identifier: arabic ? "ar_OM" : "en_US"))
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(enlarged ? .dark : .light)
    }

    private func action(_ title: LocalizedStringKey, _ icon: String, _ id: String, _ command: Int) -> some View {
        Button {
            UIApplication.shared.sendAction(#selector(UITextView.kitabWriterSample(_:)), to: nil,
                                             from: NSNumber(value: command), for: nil)
        } label: { Image(systemName: icon).frame(width: 48, height: 44) }
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier("fixture.writer." + id)
    }
}

private extension UITextView {
    @objc func kitabWriterSample(_ command: NSNumber) {
        guard isFirstResponder, accessibilityIdentifier == "tashkeel.editor",
              ProcessInfo.processInfo.arguments.contains("-writer-lifecycle"),
              markedTextRange == nil else { return }
        selectedRange = NSRange(location: 0, length: text.utf16.count)
        switch command.intValue {
        case 0: insertText(String(repeating: "قرأ الطالب الكتاب في المكتبة. ", count: 3_200))
        case 1: insertText("استمع الطلاب إلى شرح الأستاذ في القاعة")
        case 2:
            // Paste the copied Unicode into a different real text face. The
            // original OFL base has no automatic diacritization lookups.
            guard let url = Bundle.main.url(forResource: "Kitab-Regular", withExtension: "woff2"),
                  let data = try? Data(contentsOf: url), data.wkHash == WorkshopStorage.sampleDigest,
                  let face = try? WorkshopFace(data: data, index: 0) else { return }
            let other = CTFontCreateCopyWithAttributes(face.original, 24, nil, nil) as UIFont
            guard font?.fontName != other.fontName else { return }
            font = other
            paste(nil)
        default: return
        }
        resignFirstResponder()
    }
}
#endif
