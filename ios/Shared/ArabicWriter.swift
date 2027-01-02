import Foundation

struct PassageReview {
    enum Result: Sendable {
        case forms(ArabicAnalysis)
        case fontUnavailable
        case invalidPrediction
    }

    let sourceRevision: UInt64
    let choiceRevision: Int
    let result: Result
}

/// The writer and its cold/warm measurements share this complete loading
/// path. The optional model family is all-or-nothing. A failed pin leaves a
/// usable rules-only preview with the existing model-unavailable warning.
struct ArabicWriter {
    private let engine: TashkeelEngine?
    private let scorer: ArabicScorer?
    private let providers: ArabicProviders?

    init(bundle: Bundle = .main) {
        if let face = bundle.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            engine = TashkeelEngine.contextual(url: face)
        } else {
            engine = TashkeelEngine(fontURL: bundle.url(forResource: "TashkeelKitab", withExtension: "ttf"))
        }
        if let tables = ArabicScorer(url: bundle.url(forResource: "ArabicScorer", withExtension: "bin")),
           let verified = ArabicProviders(bundle: bundle) {
            scorer = tables
            providers = verified
        } else {
            scorer = nil
            providers = nil
        }
    }

    func review(_ text: String, choices: [Int: String], underlyingSukun: Bool = false) -> PassageReview.Result? {
        guard !Task.isCancelled else { return nil }
        guard let engine else { return .fontUnavailable }
        let analysis = engine.analyze(text, choices: choices, scorer: scorer, sentence: providers?.sentence,
                                      selection: providers?.selection, syntax: providers?.syntax,
                                      underlyingSukun: underlyingSukun)
        guard !Task.isCancelled else { return nil }
        guard let analysis, analysis.forms.raw.utf8.elementsEqual(text.utf8) else { return .invalidPrediction }
        return .forms(analysis)
    }
}

/// Keep loading and inference off the main actor. A background transition or
/// memory warning discards every provider together, including the syntax model.
actor PassageVocalizer {
    private var reader: ArabicWriter?

    func review(_ text: String, choices: [Int: String], underlyingSukun: Bool = false) -> PassageReview.Result? {
        guard !Task.isCancelled else { return nil }
        if reader == nil { reader = ArabicWriter() }
        return reader?.review(text, choices: choices, underlyingSukun: underlyingSukun)
    }

    func releaseFont() { reader = nil }
}
