#if DEBUG
import SwiftUI
import UIKit

/// Real UIKit text controls for exercising an installed keyboard in another process.
/// No replacement inputView, mock keyboard or custom document adapter is used here.
struct KeyboardHost: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController { HostController() }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    private final class HostController: UIViewController, UITextFieldDelegate {
        private let paragraph = UITextView()
        private let line = UITextField()
        private let password = UITextField()
        private let result = UILabel()
        private let stack = UIStackView()

        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .systemBackground
            stack.axis = .vertical
            stack.spacing = 8
            stack.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(stack)
            let guide = view.safeAreaLayoutGuide
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
                stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 14),
                stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14)
            ])
            paragraph.font = .systemFont(ofSize: 24)
            paragraph.backgroundColor = .secondarySystemBackground
            paragraph.layer.cornerRadius = 10
            paragraph.autocorrectionType = .yes
            paragraph.accessibilityIdentifier = "fixture.paragraph"
            paragraph.heightAnchor.constraint(equalToConstant: 90).isActive = true
            stack.addArrangedSubview(paragraph)
            line.accessibilityIdentifier = "fixture.line"
            line.autocorrectionType = .yes
            line.returnKeyType = .send
            line.enablesReturnKeyAutomatically = true
            line.delegate = self
            password.isSecureTextEntry = true
            password.accessibilityIdentifier = "fixture.secure"
            // Keep a genuine password form as well as a standalone message field.
            // Password AutoFill may take over both fields when they appear together.
            let standalone = ProcessInfo.processInfo.arguments.contains("-message-field")
            for field in standalone ? [line] : [line, password] {
                field.borderStyle = .roundedRect
                field.font = .systemFont(ofSize: 21)
                field.heightAnchor.constraint(equalToConstant: 44).isActive = true
                stack.addArrangedSubview(field)
            }
            let actions = UIStackView()
            actions.distribution = .fillEqually
            actions.addArrangedSubview(button("Dismiss") { [weak self] in self?.view.endEditing(true) })
            actions.addArrangedSubview(button("Select") { [weak self] in
                guard let self else { return }
                self.paragraph.text = "· كتب ·"
                self.paragraph.becomeFirstResponder()
                self.paragraph.selectedRange = NSRange(location: 2, length: 3)
            })
            actions.addArrangedSubview(button("Split") { [weak self] in
                guard let self else { return }
                self.paragraph.text = "· بَ ·"
                self.paragraph.becomeFirstResponder()
                self.paragraph.selectedRange = NSRange(location: 2, length: 1)
            })
            actions.addArrangedSubview(button("Clear") { [weak self] in
                self?.paragraph.text = ""
                self?.line.text = ""
                self?.result.text = "0"
            })
            actions.addArrangedSubview(button("Send") { [weak self] in
                guard let self else { return }
                let count = self.paragraph.text.utf16.count
                self.view.endEditing(true)
                self.result.text = "Sent \(count)"
            })
            actions.heightAnchor.constraint(equalToConstant: 44).isActive = true
            stack.addArrangedSubview(actions)
            result.text = "0"
            result.accessibilityIdentifier = "fixture.submissions"
            stack.addArrangedSubview(result)
        }

        private func button(_ title: String, action: @escaping () -> Void) -> UIButton {
            let item = UIButton(type: .system, primaryAction: UIAction(title: title) { _ in action() })
            item.accessibilityIdentifier = "fixture." + title.lowercased()
            return item
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            result.text = String((Int(result.text ?? "") ?? 0) + 1)
            textField.resignFirstResponder()
            return false
        }
    }
}
#endif
