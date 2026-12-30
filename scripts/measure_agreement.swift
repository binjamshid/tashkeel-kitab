import Foundation

/// Offline evaluation only. The input contains no labels or target positions.
/// Return marks and decisions for every occurrence, without the source letters.
@main
struct MeasureAgreement {
    struct Source: Encodable {
        let mode, sign, role: String
        let needsReview: Bool
    }

    struct Observation: Encodable {
        let offset: Int
        let marks: [String]
        let role, state, sign: String
        let carrier: Int?
        let conflict, review, protected: Bool
        let reference: Source?
    }

    enum Failure: Error { case asset, input, alignment, output, empty }

    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 2, isatty(STDOUT_FILENO) == 0, let providers = ArabicProviders(),
              let scorer = ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin"))
        else { throw Failure.asset }
        let model: TashkeelEngine?
        if let face = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            model = TashkeelEngine.contextual(url: face)
        } else {
            model = TashkeelEngine(fontURL: URL(fileURLWithPath: args[1]))
        }
        guard let engine = model else { throw Failure.asset }
        let encoder = JSONEncoder()
        var lines = 0
        while let text = readLine() {
            try autoreleasepool {
                guard !text.isEmpty, ArabicAnalysis.acceptsLength(text) else { throw Failure.input }
                guard let result = engine.analyze(text, scorer: scorer, sentence: providers.sentence,
                                                  selection: providers.selection, syntax: providers.syntax),
                      result.forms.raw.utf8.elementsEqual(text.utf8) else { throw Failure.output }
                let references = ArabicVerseGrammar.bundled?.entries(in: result)
                let observations = try result.words.map { word -> Observation in
                    let bases = word.full.unicodeScalars.filter { !EngineGlyph.isMark($0) }
                    guard bases.elementsEqual(word.source.unicodeScalars),
                          (text as NSString).substring(with: word.range).utf8.elementsEqual(word.source.utf8)
                    else { throw Failure.alignment }
                    let d = word.decision
                    let ref = references?[word.id]?.primary
                    return Observation(offset: word.id, marks: word.full.map { String($0.unicodeScalars.dropFirst()) },
                                       role: d.role, state: d.state, sign: d.sign, carrier: d.carrier,
                                       conflict: word.conflict, review: d.uncertain || word.limitedContext,
                                       protected: word.protected,
                                       reference: ref.map { Source(mode: $0.mode, sign: $0.sign,
                                                                   role: $0.role, needsReview: $0.needsReview) })
                }
                print(String(decoding: try encoder.encode(observations), as: UTF8.self))
                lines += 1
            }
        }
        guard lines > 0 else { throw Failure.empty }
    }
}
