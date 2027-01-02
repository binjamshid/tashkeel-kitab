import Foundation

/// Verify the real search path against every numbered verse in the pinned resource.
@main
struct CheckWitnesses {
    enum Failure: Error { case missingResources, missingMatch(String), changedReading(String), coverage }

    static func main() throws {
        let index = ArabicWitness.shared
        guard let providers = ArabicProviders(), let grammar = ArabicVerseGrammar.bundled
        else { throw Failure.missingResources }
        let data = try Data(contentsOf: URL(fileURLWithPath: "ios/Resources/tanzil-plain.txt"))
        let status = index.lookup("")
        let args = CommandLine.arguments
        guard args.count == 2, status.hasQuran, status.hasNotes,
              let scorer = ArabicScorer(url: URL(fileURLWithPath: "ios/Resources/ArabicScorer.bin"))
        else { throw Failure.missingResources }
        let url = URL(fileURLWithPath: args[1])
        guard let engine = TashkeelEngine(fontURL: url) ?? TashkeelEngine.contextual(url: url),
              ReadingPolicy.bundled != nil else { throw Failure.missingResources }
        var ids = Set<String>()
        var indexed = 0, attributed = 0
        var restored = 0, withheld = 0, selected = 0, literal = 0, words = 0
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            where line.first?.isNumber == true {
            let fields = line.split(separator: "|")
            guard fields.count == 3, let chapter = Int(fields[0]), let number = Int(fields[1]),
                  let source = index.verse(chapter: chapter, number: number),
                  ids.insert(source.id).inserted, let reference = grammar.words(in: source),
                  reference.count == source.words.count else { throw Failure.coverage }
            let assigned = reference.compactMap { $0 }.count
            indexed += assigned
            try autoreleasepool {
                guard let result = engine.analyze(source.text, scorer: scorer, sentence: providers.sentence,
                                                      selection: providers.selection, syntax: providers.syntax),
                      result.forms.full.utf8.elementsEqual(source.text.utf8)
                else { throw Failure.changedReading(source.id) }
            }
            let bare = String(source.text.unicodeScalars.filter { !ArabicWitness.Word.isMark($0) })
            let report = index.lookup(bare)
            guard !report.truncated,
                  let hit = report.matches.first(where: { $0.passage.id == source.id && $0.complete }),
                  hit.inputRange == NSRange(location: 0, length: bare.utf16.count),
                  !hit.embedded, !hit.folded, !hit.punctuated, hit.conflicts.isEmpty
            else { throw Failure.missingMatch(source.id) }
            let alternatives = report.matches.filter { $0.inputRange == hit.inputRange }
            if source.words.count < 4 || alternatives.count > 1 {
                guard !hit.confirmed, report.protectedWords.isEmpty else { throw Failure.changedReading(source.id) }
                withheld += 1
                if bare.utf8.elementsEqual(source.text.utf8) {
                    guard report.verbatimVerse else { throw Failure.changedReading(source.id) }
                    literal += 1
                } else {
                    guard let position = report.matches.firstIndex(where: { $0.passage.id == source.id && $0.complete }),
                          let chosen = report.preview(position, for: bare, preserving: [:]),
                          chosen.count == source.words.count else { throw Failure.changedReading(source.id) }
                    try autoreleasepool {
                        guard let preview = engine.analyze(bare, choices: chosen, scorer: scorer,
                                                           sentence: providers.sentence, selection: providers.selection,
                                                           syntax: providers.syntax),
                              preview.forms.raw.utf8.elementsEqual(bare.utf8),
                              preview.forms.full.utf8.elementsEqual(source.text.utf8),
                              preview.words.allSatisfy({ !$0.protected }),
                              grammar.entries(in: preview) == nil else { throw Failure.changedReading(source.id) }
                    }
                    selected += 1
                }
            } else {
                let tokens = ArabicWitness.Word.scan(bare)
                guard hit.confirmed, report.protectedWords.count == source.words.count,
                      tokens.count == source.words.count else { throw Failure.changedReading(source.id) }
                for (token, expected) in zip(tokens, source.words) {
                    guard let value = report.protectedWords[token.range.location],
                          value.utf8.elementsEqual(expected.raw.utf8) else { throw Failure.changedReading(source.id) }
                }
                try autoreleasepool {
                    guard let result = engine.analyze(bare, scorer: scorer, sentence: providers.sentence,
                                                      selection: providers.selection, syntax: providers.syntax),
                          result.forms.full.utf8.elementsEqual(source.text.utf8),
                          result.protectedVerse?.id == source.id,
                          let notes = grammar.entries(in: result), notes.count == assigned,
                          result.words.count == reference.count
                    else { throw Failure.changedReading(source.id) }
                    for i in result.words.indices {
                        let occurrence = notes[result.words[i].id]
                        guard occurrence?.sourceID == reference[i]?.sourceID,
                              occurrence?.position == reference[i]?.position else { throw Failure.changedReading(source.id) }
                    }
                    attributed += notes.count
                }
                restored += 1
            }
            words += source.words.count
        }
        guard ids.count == 6236, words == 77800, indexed == 77797, attributed > 0,
              restored + withheld == ids.count,
              restored == 5381, withheld == 855, selected > 0, selected + literal == withheld else { throw Failure.coverage }
        print("Indexed \(indexed) cited word positions. Verified \(attributed) exact editor joins.")
        print("Explicit reading checks \(selected), already literal \(literal).")
        print("Located \(ids.count) verses, \(words) words. Restored \(restored), withheld \(withheld) short or competing readings.")
    }
}
