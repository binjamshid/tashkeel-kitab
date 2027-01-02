import Foundation

/// Local diagnostics only. Do not send text or source tokens to external services.
@main
struct CorpusProbe {
    struct Morphology: Encodable {
        let offset: Int
        let length: Int
        let state: String
        let pos: String
        let role: String
        let governor: Int
        let uncertain: Bool
        let conflict: Bool
        let ending: String
    }

    static func main() throws {
        let morphology = CommandLine.arguments.last == "--morphology"
        let trace = CommandLine.arguments.last == "--selection-data"
        var args = CommandLine.arguments
        if morphology || trace { args.removeLast() }
        let underlying = args.last == "--underlying-sukun"
        if underlying { args.removeLast() }
        var syntax: ArabicSyntax?
        if args.count >= 6, args[args.count-3] == "--syntax" {
            syntax = ArabicSyntax(url: URL(fileURLWithPath: args[args.count-2]), expectedDigest: args.last!)
            guard syntax != nil else { throw Failure.invalidSetup }
            args.removeLast(3)
        }
        guard [3, 5, 7].contains(args.count), !trace || args.count == 5 else { throw Failure.invalidSetup }
        let url = URL(fileURLWithPath: args[1])
        guard let engine = TashkeelEngine(fontURL: url) ?? TashkeelEngine.contextual(url: url),
              let model = ArabicScorer(url: URL(fileURLWithPath: args[2])),
              isatty(STDOUT_FILENO) == 0 else { throw Failure.invalidSetup }
        var sentence: ArabicSentence?
        if args.count >= 5 {
            sentence = ArabicSentence(url: URL(fileURLWithPath: args[3]), expectedDigest: args[4])
            guard sentence != nil else { throw Failure.invalidSetup }
        }
        var selection: ArabicSelection?
        if args.count == 7 {
            selection = ArabicSelection(url: URL(fileURLWithPath: args[5]), digest: args[6], provider: args[4])
            guard selection != nil else { throw Failure.invalidSetup }
        }
        let encoder = JSONEncoder()
        var rows = 0
        while let line = readLine() {
            try autoreleasepool {
                var evidence = [ArabicSelection.Evidence]()
                let inspect: ((ArabicSelection.Evidence) -> Void)? = trace ? { evidence.append($0) } : nil
                guard let result = engine.analyze(line, scorer: model, sentence: sentence, selection: selection, syntax: syntax,
                                                  underlyingSukun: underlying, observe: inspect),
                      result.forms.raw.utf8.elementsEqual(line.utf8) else { throw Failure.invalidOutput }
                if trace {
                    print(String(decoding: try encoder.encode(evidence), as: UTF8.self))
                } else if morphology {
                    let tokens = result.words.map { w in
                        let ending = (w.full.last?.unicodeScalars ?? "".unicodeScalars).filter(EngineGlyph.isMark)
                        return Morphology(offset: w.id, length: w.range.length, state: w.decision.state,
                                          pos: w.decision.pos, role: w.decision.role, governor: w.governor ?? -1,
                                          uncertain: w.decision.uncertain || w.limitedContext,
                                          conflict: w.conflict, ending: String(ending))
                    }
                    print(String(decoding: try encoder.encode(tokens), as: UTF8.self))
                } else {
                    let uncertain = result.words.filter { $0.conflict || $0.decision.uncertain }.count
                    print(uncertain, result.forms.full, separator: "\t")
                }
            }
            rows += 1
        }
        if rows == 0 { throw Failure.invalidSetup }
    }

    enum Failure: Error { case invalidSetup, invalidOutput }
}
