import Foundation

/// The detached Core Text initializer is not cancellable. Retain a single in-flight
/// request until it completes, even after iOS asks this extension to release memory.
@MainActor
final class KeyboardEngineLoader {
    private let load: @MainActor () async -> TashkeelEngine?
    private var generation: UInt64 = 0
    private var activeGeneration: UInt64?
    private var reloadRequested = false
    private var failed = false

    private(set) var engine: TashkeelEngine?
    var onReady: (() -> Void)?

    init(load: @escaping @MainActor () async -> TashkeelEngine?) {
        self.load = load
    }

    convenience init(fontURL: URL?) {
        self.init {
            await Task.detached(priority: .userInitiated) {
                TashkeelEngine(fontURL: fontURL)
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
            let result = await load()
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
            self.engine = result
            self.onReady?()
        }
    }

    func discard() {
        generation &+= 1
        reloadRequested = false
        engine = nil
    }
}
