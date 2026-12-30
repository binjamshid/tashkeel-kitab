import Foundation

/// Offline diagnostic for synthetic fixture JSON and local, authorized evaluation sets.
@main
struct MeasureAnalysis {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 4, let engine = TashkeelEngine(fontURL: URL(fileURLWithPath: args[1]))
        else { fatalError("Expected pinned font, input TSV and a mode") }
        guard let providers = ArabicProviders() else { fatalError("Invalid editor resources") }
        let prefix = ArabicProviders.keyboard()
        guard (prefix != nil) == (ArabicProviders.keyboardPin != nil) else { fatalError("Invalid keyboard resource") }
        let editor: TashkeelEngine
        if let url = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            guard let face = TashkeelEngine.contextual(url: url) else { fatalError("Invalid editor face") }
            editor = face
        } else { editor = engine }
        let tsv = try String(contentsOfFile: args[2], encoding: .utf8)
        let source = tsv.split(separator: "\n").dropFirst().map { String($0.split(separator: "\t")[1]) }
        guard source.count == 28, Set(source).count == 21 else { fatalError("Fixture count changed") }
        var outputs: [String: String] = [:]
        let scorer = args[3] != "rules" ? ArabicScorer(url: URL(fileURLWithPath: "ios/Resources/ArabicScorer.bin")) : nil
        if args[3] != "rules" && scorer == nil { fatalError("Scorer unavailable") }
        for text in source {
            let output: String?
            switch args[3] {
            case "rules": output = engine.analyze(text, scorer: scorer)?.forms.full
            case "hybrid":
                output = editor.analyze(text, scorer: scorer, sentence: providers.sentence,
                                        selection: providers.selection, syntax: providers.syntax)?.forms.full
            case "keyboard": output = engine.keyboardForms(for: text, scorer: scorer, predictor: prefix)?.full
            case "typing":
                let words = text.split(separator: " ").map(String.init)
                var predicted: [String] = []
                for word in words {
                    let context = (Array(predicted.suffix(2)) + [word]).joined(separator: " ")
                    guard let last = engine.keyboardForms(for: context, scorer: scorer, predictor: prefix)?.full.split(separator: " ").last else {
                        fatalError("No pending-word prediction")
                    }
                    predicted.append(String(last))
                }
                output = predicted.joined(separator: " ")
            default: fatalError("Unknown evaluation mode")
            }
            guard let output else { fatalError("Missing result") }
            outputs[text] = output
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        FileHandle.standardOutput.write(try encoder.encode(outputs))
    }
}
