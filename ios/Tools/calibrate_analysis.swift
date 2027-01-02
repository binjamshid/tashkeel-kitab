import Foundation

/// Evaluate candidate disagreements off-device without ever training on the test set.
@main
struct CalibrationProbe {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3, let engine = TashkeelEngine(fontURL: URL(fileURLWithPath: args[1])),
              let model = ArabicScorer(url: URL(fileURLWithPath: args[2])), isatty(STDOUT_FILENO) == 0
        else { throw Failure.invalidSetup }
        while let text = readLine() {
            try autoreleasepool {
                let words = text.components(separatedBy: " ")
                guard let baseline = engine.forms(for: text)?.full.components(separatedBy: " "),
                      baseline.count == words.count else { throw Failure.invalidOutput }
                let ranked = model.predict(words, baseline: baseline, leftOnly: false)
                let decisions = ArabicGrammar.analyze(words, baseline: ranked)
                for i in words.indices {
                    let d = decisions[i]
                    let header = [String(words.count), String(i), d.role, d.pos, d.uncertain ? "1" : "0",
                                  d.governor == nil ? "0" : "1", String(d.carrier ?? -1)]
                    print((header + [baseline[i], ranked[i], d.reading]).joined(separator: "\t"))
                }
            }
        }
    }
    enum Failure: Error { case invalidSetup, invalidOutput }
}
