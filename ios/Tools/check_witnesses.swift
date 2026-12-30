import Foundation

/// Verify the real search path against every numbered verse in the pinned resource.
@main
struct CheckWitnesses {
    enum Failure: Error { case missingResources, missingMatch(String), changedReading(String), coverage }

    static func main() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: "ios/Resources/tanzil-plain.txt"))
        let notes = try Data(contentsOf: URL(fileURLWithPath: "ios/Resources/Witnesses.json"))
        let index = ArabicWitness.Index(notes: notes, verses: data)
        let status = index.lookup("")
        guard status.hasQuran && status.hasNotes else { throw Failure.missingResources }
        var ids = Set<String>()
        var restored = 0, withheld = 0, words = 0
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            where line.first?.isNumber == true {
            let fields = line.split(separator: "|")
            guard fields.count == 3, let chapter = Int(fields[0]), let number = Int(fields[1]),
                  let source = index.verse(chapter: chapter, number: number),
                  ids.insert(source.id).inserted else { throw Failure.coverage }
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
            } else {
                let tokens = ArabicWitness.Word.scan(bare)
                guard hit.confirmed, report.protectedWords.count == source.words.count,
                      tokens.count == source.words.count else { throw Failure.changedReading(source.id) }
                for (token, expected) in zip(tokens, source.words) {
                    guard let value = report.protectedWords[token.range.location],
                          value.utf8.elementsEqual(expected.raw.utf8) else { throw Failure.changedReading(source.id) }
                }
                restored += 1
            }
            words += source.words.count
        }
        guard ids.count == 6236, words == 77800, restored + withheld == ids.count,
              restored == 5381, withheld == 855 else { throw Failure.coverage }
        print("Located \(ids.count) verses, \(words) words. Restored \(restored), withheld \(withheld) short or competing readings.")
    }
}
