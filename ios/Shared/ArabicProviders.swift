import Foundation

/// Optional app-only resources are bound to this build, never to a selected
/// display font. A partial or damaged set disables the optional providers.
struct ArabicProviders: Sendable {
    static let sentencePin: String? = nil
    static let selectionPin: String? = nil
    static let syntaxPin: String? = nil
    static let keyboardPin: String? = nil

    static func keyboard(bundle: Bundle = .main) -> ArabicSentence? {
        guard let pin = keyboardPin else { return nil }
        return ArabicSentence(url: bundle.url(forResource: "ArabicKeys", withExtension: "bin"),
                              expectedDigest: pin, keyboard: true)
    }

    let sentence: ArabicSentence?
    let selection: ArabicSelection?
    let syntax: ArabicSyntax?

    init?(bundle: Bundle = .main) {
        let sentenceURL = bundle.url(forResource: "ArabicSentence", withExtension: "bin")
        let selectionURL = bundle.url(forResource: "ArabicSelection", withExtension: "json")
        let syntaxURL = bundle.url(forResource: "ArabicSyntax", withExtension: "bin")
        guard (sentenceURL != nil) == (Self.sentencePin != nil),
              (selectionURL != nil) == (Self.selectionPin != nil),
              (syntaxURL != nil) == (Self.syntaxPin != nil) else { return nil }
        if let digest = Self.sentencePin {
            guard let model = ArabicSentence(url: sentenceURL, expectedDigest: digest) else { return nil }
            sentence = model
        } else { sentence = nil }
        if let digest = Self.selectionPin {
            guard let provider = Self.sentencePin, let url = selectionURL,
                  let tree = ArabicSelection(url: url, digest: digest, provider: provider) else { return nil }
            selection = tree
        } else { selection = nil }
        if let digest = Self.syntaxPin {
            guard let model = ArabicSyntax(url: syntaxURL, expectedDigest: digest) else { return nil }
            syntax = model
        } else { syntax = nil }
    }
}
