import Foundation

/// Feed only the original two-word prefix and current composition. The
/// benchmark must never hand the predictor an upcoming token.
@main
struct KeyboardProbe {
    enum Failure: Error { case setup, output, empty }
    static func main() throws {
        let args = CommandLine.arguments
        guard [3,5].contains(args.count), isatty(STDOUT_FILENO) == 0,
              let engine = TashkeelEngine(fontURL: URL(fileURLWithPath: args[1])),
              let tables = ArabicScorer(url: URL(fileURLWithPath: args[2])) else { throw Failure.setup }
        var predictor: ArabicSentence?
        if args.count == 5 {
            predictor = ArabicSentence(url: URL(fileURLWithPath: args[3]), expectedDigest: args[4], keyboard: true)
            guard predictor != nil else { throw Failure.setup }
        }
        var rows = 0
        while let line = readLine() {
            try autoreleasepool {
                let words = line.split(separator: " ").map(String.init)
                var output = [String]()
                for i in words.indices {
                    let input = words[max(0,i-2)...i].joined(separator: " ")
                    guard let result = engine.keyboardForms(for: input, scorer: tables, predictor: predictor),
                          let current = result.full.split(separator: " ").last else { throw Failure.output }
                    output.append(String(current))
                }
                print("0", output.joined(separator: " "), separator: "\t")
                rows += 1
            }
        }
        guard rows > 0 else { throw Failure.empty }
    }
}
