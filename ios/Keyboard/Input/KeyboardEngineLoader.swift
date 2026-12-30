import Foundation

/// The detached Core Text initializer is not cancellable. Retain a single in-flight
/// request until it completes, even after iOS asks this extension to release memory.
@MainActor
final class KeyboardEngineLoader {
    private let load: @MainActor () async -> (TashkeelEngine?, ArabicScorer?, ArabicSentence?)
    private var generation: UInt64 = 0
    private var activeGeneration: UInt64?
    private var reloadRequested = false
    private var failed = false

    private(set) var engine: TashkeelEngine?
    private(set) var scorer: ArabicScorer?
    private(set) var predictor: ArabicSentence?
    var onReady: (() -> Void)?
    var hasReducedSuggestions: Bool {
        engine != nil && (scorer == nil || (ArabicProviders.keyboardPin != nil && predictor == nil))
    }

    init(load: @escaping @MainActor () async -> TashkeelEngine?) {
        self.load = { (await load(), nil, nil) }
    }

    init(fontURL: URL?) {
        self.load = {
            await Task.detached(priority: .userInitiated) {
                (TashkeelEngine(fontURL: fontURL),
                 ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin")),
                 ArabicProviders.keyboard())
            }.value
        }
    }

    func prepare() {
        guard engine == nil, !failed else { return }
        if let activeGeneration {
            if generation != activeGeneration { reloadRequested = true }
            return
        }
        let requested = generation
        activeGeneration = requested
        Task { [weak self, load] in
            let (result, model, predictor) = await load()
            guard let self else { return }
            self.activeGeneration = nil
            if requested != self.generation {
                if self.reloadRequested {
                    self.reloadRequested = false
                    self.prepare()
                }
                return
            }
            self.failed = result == nil
            self.scorer = model
            self.predictor = predictor
            self.engine = result
            self.onReady?()
        }
    }

    func discard() {
        generation &+= 1
        reloadRequested = false
        scorer = nil
        predictor = nil
        engine = nil
    }
}
