import Foundation

/// Compare numeric inference from a supplied local artifact against a
/// separate implementation. No app or extension accepts arbitrary weights.
@main
struct CompareSentence {
    enum Failure: Error { case arguments, prediction, empty }
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4, isatty(STDOUT_FILENO) == 0 else { throw Failure.arguments }
        let url = URL(fileURLWithPath: args[1]), digest = args[2]
        let syntax = args[3] == "syntax" ? ArabicSyntax(url: url, expectedDigest: digest) : nil
        let model = syntax == nil ? ArabicSentence(url: url, expectedDigest: digest, keyboard: args[3] == "keys") : nil
        guard (args[3] == "syntax" && syntax != nil) || (["keys", "editor"].contains(args[3]) && model != nil)
        else { throw Failure.arguments }
        var count = 0
        while let line = readLine() {
            let words = line.components(separatedBy: " ")
            if let syntax {
                guard let out = syntax.predict(words), out.count == words.count else { throw Failure.prediction }
                let labels = try out.map { item -> String in
                    guard let h = item else { throw Failure.prediction }
                    return "\(h.part.rawValue),\(h.link.rawValue),\(h.state.rawValue),\(h.head ?? -1)"
                }
                count += labels.count
                print(labels.joined(separator: " "))
            } else {
                guard let readings = model?.predict(words), readings.count == words.count else { throw Failure.prediction }
                let full = zip(words, readings).map { $0.1?.full ?? $0.0 }
                count += readings.compactMap { $0 }.count
                print(full.joined(separator: " "))
            }
        }
        if count == 0 { throw Failure.empty }
    }
}
