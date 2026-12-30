import Foundation

/// For scripts/measure_editor.py. Only developer-supplied diagnostic corpora.
@main
struct CorpusProbe {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { throw Failure.invalidSetup }
        let url = URL(fileURLWithPath: args[1])
        guard let engine = TashkeelEngine(fontURL: url) ?? TashkeelEngine.contextual(url: url),
              let model = ArabicScorer(url: URL(fileURLWithPath: args[2])),
              isatty(STDOUT_FILENO) == 0 else { throw Failure.invalidSetup }
        var rows = 0
        while let line = readLine() {
            try autoreleasepool {
                guard let result = engine.analyze(line, scorer: model) else { throw Failure.invalidOutput }
                let uncertain = result.words.filter { $0.conflict || $0.decision.uncertain }.count
                print(uncertain, result.forms.full, separator: "\t")
            }
            rows += 1
        }
        if rows == 0 { throw Failure.invalidSetup }
    }

    enum Failure: Error { case invalidSetup, invalidOutput }
}
