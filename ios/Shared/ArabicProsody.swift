import Foundation

/// Bounded metrical evidence for an explicitly requested reading. A fit is a
/// possible scansion. It carries no source attribution or authority to edit.
enum ArabicProsody {
    struct Match: Sendable {
        let ar, en: String
        let feet: [String]
        fileprivate let changes: Int
    }

    struct Line: Sendable {
        let text, rhythm: String
        let matches: [Match]
    }

    struct Suggestion: Sendable {
        let id: Int
        let reading, preview: String
        let fits: [Match]
    }

    struct Study: Sendable {
        let lines: [Line]
        let common: [Match]
        let suggestions: [Suggestion]
        let repeatedEnding: String?
    }

    // A moving consonant is 1 and an unvowelled position is 0. Keep the
    // actual feet, including the common licensed changes, for inspection.
    private struct Foot {
        let name, rhythm: String
        init(_ name: String, _ rhythm: String) { self.name = name; self.rhythm = rhythm }
    }

    private struct Index {
        var first: [String: [Match]] = [:]
        var second: [String: [Match]] = [:]

        mutating func register(_ ar: String, _ en: String, _ body: [[Foot]], _ first: [Foot],
                               _ second: [Foot]? = nil) {
            func add(_ feet: [[Foot]], _ table: inout [String: [Match]], _ i: Int = 0,
                     _ code: String = "", _ path: [String] = [], _ changes: Int = 0) {
                if i == feet.count {
                    table[code, default: []].append(Match(ar: ar, en: en, feet: path, changes: changes))
                    return
                }
                for (variant, foot) in feet[i].enumerated() {
                    add(feet, &table, i+1, code + foot.rhythm, path + [foot.name], changes + (variant == 0 ? 0 : 1))
                }
            }
            add(body + [first], &self.first)
            add(body + [second ?? first], &self.second)
        }
    }

    private static let patterns: Index = {
        let faul = Foot("فَعُولُنْ", "11010"), shortFaul = Foot("فَعُولُ", "1101")
        let long = Foot("مَفَاعِيلُنْ", "1101010"), held = Foot("مَفَاعِلُنْ", "110110")
        let shortened = Foot("مَفَاعِيلُ", "110101")
        let fa = Foot("فَاعِلُنْ", "10110"), quick = Foot("فَعِلُنْ", "1110")
        let cut = Foot("فَاعِلْ", "1010"), light = Foot("فَعَلْ", "110")
        let faat = Foot("فَاعِلَاتُنْ", "1011010"), quickFaat = Foot("فَعِلَاتُنْ", "111010")
        let musta = Foot("مُسْتَفْعِلُنْ", "1010110"), reduced = Foot("مُتَفْعِلُنْ", "110110")
        let folded = Foot("مُفْتَعِلُنْ", "101110")
        let waafir = Foot("مُفَاعَلَتُنْ", "1101110"), silent = Foot("مُفَاعَلْتُنْ", "1101010")
        let kaamil = Foot("مُتَفَاعِلُنْ", "1110110"), quiet = Foot("مُتْفَاعِلُنْ", "1010110")
        let split = Foot("مَفْعُولَاتُ", "1010101")
        let a = [faul, shortFaul], b = [fa, quick], t = [faat, quickFaat]
        let r = [musta, reduced, folded], k = [kaamil, quiet], w = [waafir, silent]
        var map = Index()
        map.register("الطويل", "Ṭawīl", [a, [long, held], a], [held], [long, held, faul])
        map.register("المديد", "Madīd", [t, b], [faat, fa], [faat, fa, cut])
        map.register("البسيط", "Basīṭ", [r, b, r], [quick], [quick, cut])
        map.register("الوافر", "Wāfir", [w, w], [faul])
        map.register("الوافر", "Wāfir", [w], w)
        map.register("الكامل", "Kāmil", [k, k], k, k + [Foot("مُتَفَاعِلْ", "111010")])
        map.register("الكامل", "Kāmil", [k], k)
        map.register("الهزج", "Hazaj", [[long, shortened]], [long], [long, faul])
        map.register("الرجز", "Rajaz", [r, r], r)
        map.register("الرجز", "Rajaz", [r], r)
        map.register("الرمل", "Ramal", [t, t], b, b + [faat])
        map.register("الرمل", "Ramal", [t], t)
        map.register("السريع", "Sarīʿ", [r, r], b, b + [cut])
        map.register("المنسرح", "Munsariḥ", [r, [split, Foot("مَفْعُلَاتُ", "101101")]], [folded])
        map.register("الخفيف", "Khafīf", [t, [musta, reduced]], t)
        map.register("المضارع", "Muḍāriʿ", [[shortened, held]], [faat])
        map.register("المقتضب", "Muqtaḍab", [[Foot("مَفْعُلَاتُ", "101101"), Foot("مَعُولَاتُ", "110101")]], [folded])
        map.register("المجتث", "Mujtathth", [[musta, reduced]], t)
        map.register("المتقارب", "Mutaqārib", [a, a, a], a + [light], [faul, light, Foot("فَعْ", "10")])
        map.register("المتدارك", "Mutadārik", [b, b, b], b)
        return map
    }()

    private enum Position { case first, second, single }
    private static func matches(_ code: String, _ position: Position) -> [Match] {
        var options = position == .second ? [] : patterns.first[code] ?? []
        if position != .first { options.append(contentsOf: patterns.second[code] ?? []) }
        var seen = Set<String>()
        return options.sorted { a, b in
            a.changes == b.changes ? a.ar < b.ar : a.changes < b.changes
        }.filter { seen.insert($0.ar).inserted }
    }

    static func matches(_ code: String) -> [Match] { matches(code, .single) }

    private enum Tail { case moving, long, still, nunation }
    private static let solar = Set("تثدذرزسشصضطظلن".unicodeScalars)

    /// Prefer refusal to silently inventing a short vowel. Treat the end
    /// of a hemistich as lengthened without adding a mark to the source.
    static func sound(_ text: String) -> String? {
        guard !text.isEmpty, text.utf16.prefix(1025).count <= 1024 else { return nil }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard (1...24).contains(words.count) else { return nil }
        var code = ""
        var tail = Tail.moving
        func elide() -> Bool {
            switch tail {
            case .long: code.removeLast()
            case .nunation: code.removeLast(); code.append("1")
            case .still: return false
            case .moving: break
            }
            tail = .moving
            return true
        }

        for (wordIndex, word) in words.enumerated() {
            guard let units = ArabicMarks.units(String(word)), units.count <= 48,
                  units.allSatisfy({ Set($0).count == $0.count && $0.filter(ArabicMarks.short).count <= 1
                      && !($0.contains("ّ") && $0.contains("ْ")) }) else { return nil }
            let letters = units.map { $0[0] }
            let key = String(String.UnicodeScalarView(letters))
            let article = ["وبال", "فبال", "وكال", "فكال", "بال", "كال", "وال", "فال", "ال"]
                .first { key.hasPrefix($0) && letters.count > $0.count }
            let prefix = article.map { $0.count - 2 }
            var skipLam = false
            for i in units.indices {
                let unit = units[i], letter = unit[0], final = i == units.count-1
                let vowel = unit.first(where: ArabicMarks.short)
                if i == prefix {
                    if code.isEmpty { code.append("1") }
                    else if !elide() { return nil }
                    tail = .moving
                    skipLam = solar.contains(letters[i+2]) && units[i+2].contains("ّ")
                    continue
                }
                if let prefix, i == prefix+1 {
                    if !skipLam {
                        if solar.contains(letters[i+1]) { return nil }
                        code.append("0")
                        tail = .still
                    }
                    continue
                }
                if i == 0, letter == "ا", !code.isEmpty, units.count > 2, units[1].contains("ْ") {
                    guard elide() else { return nil }
                    continue
                }
                if final && (letter == "ا" || letter == "ى") && i > 0 && units[i-1].contains("ً") { continue }
                if final && letter == "ا" && i > 1 && letters[i-1] == "و" && units[i-2].contains("ُ") && vowel == nil {
                    continue
                }
                if unit.contains("ّ") {
                    guard !code.isEmpty, tail == .moving else { return nil }
                    code.append("0")
                    tail = .still
                }
                if letter == "آ" && vowel == nil {
                    code += "10"
                    tail = .long
                } else if let vowel {
                    switch vowel {
                    case "ْ":
                        guard !code.isEmpty, tail == .moving || (final && wordIndex == words.count-1) else { return nil }
                        code.append("0")
                        tail = .still
                    case "َ", "ُ", "ِ":
                        code.append("1")
                        tail = .moving
                        if unit.contains("ٰ") && (final || letters[i+1] != "ى") {
                            code.append("0")
                            tail = .long
                        }
                    case "ً", "ٌ", "ٍ":
                        guard final || i+2 == units.count && vowel == "ً" && ["ا","ى"].contains(letters[i+1]) else { return nil }
                        code += "10"
                        tail = .nunation
                    default: return nil
                    }
                } else {
                    guard i > 0, tail == .moving else { return nil }
                    let previous = units[i-1]
                    guard ((letter == "ا" || letter == "ى") && previous.contains("َ")) ||
                            (letter == "و" && previous.contains("ُ")) || (letter == "ي" && previous.contains("ِ"))
                    else { return nil }
                    code.append("0")
                    tail = .long
                }
            }
        }
        if tail == .moving { code.append("0") }
        return code.isEmpty ? nil : code
    }

    /// Split on explicit half-line boundaries, never across an unsupported
    /// word. Limit both the passage and the number of candidate replays.
    static func study(_ analysis: ArabicAnalysis, accepted: [Int: String]) -> Study? {
        let source = analysis.forms.raw
        guard !analysis.partial, !analysis.words.isEmpty, analysis.words.count <= 192,
              source.utf16.prefix(4097).count <= 4096, analysis.referenceAvailable,
              !analysis.words.contains(where: { $0.protected || $0.limitedContext }) else { return nil }
        let witnesses = ArabicWitness.shared.lookup(source)
        guard !witnesses.truncated, !witnesses.verbatimVerse,
              !witnesses.matches.contains(where: { $0.passage.isVerse || $0.passage.note?.fullyMarked == true })
        else { return nil }
        let input = source as NSString
        var groups: [[ArabicAnalysis.Word]] = [[]]
        var start = 0
        func allowed(_ gap: String) -> Bool {
            gap.allSatisfy { $0.isWhitespace || "،.؛؟!،:«»“”*…#|/٭".contains($0) }
        }
        for word in analysis.words {
            guard word.id >= start, NSMaxRange(word.range) <= input.length else { return nil }
            let gap = input.substring(with: NSRange(location: start, length: word.id-start))
            guard allowed(gap) else { return nil }
            if start > 0, gap.contains(where: { $0.isNewline || "*…#|٭".contains($0) })
                || gap.contains("//") || gap.contains("...") {
                guard groups.count < 8 else { return nil }
                groups.append([])
            }
            groups[groups.count-1].append(word)
            start = NSMaxRange(word.range)
        }
        guard allowed(input.substring(from: start)), groups.count == 1 || groups.count.isMultiple(of: 2),
              groups.allSatisfy({ (2...24).contains($0.count) }) else { return nil }

        func position(_ n: Int) -> Position {
            groups.count == 1 ? .single : n.isMultiple(of: 2) ? .first : .second
        }
        func line(_ n: Int, replacing id: Int? = nil, with replacement: String = "") -> Line? {
            let text = groups[n].map { $0.id == id ? replacement : $0.full }.joined(separator: " ")
            guard let rhythm = sound(text) else { return nil }
            return Line(text: text, rhythm: rhythm, matches: matches(rhythm, position(n)))
        }
        let rows = groups.indices.compactMap { line($0) }
        guard rows.count == groups.count, let first = rows.first else { return nil }
        let common = first.matches.filter { m in rows.dropFirst().allSatisfy { $0.matches.contains { $0.ar == m.ar } } }
        var endings = [String]()
        for n in groups.indices where !n.isMultiple(of: 2) {
            guard let word = groups[n].last, let units = ArabicMarks.units(word.full),
                  let last = units.last?.first, !"اوىيةه".unicodeScalars.contains(last) else { continue }
            endings.append(String(last))
        }
        let ending = endings.count > 1 && endings.count*2 == groups.count && Set(endings).count == 1 ? endings.first : nil

        var suggestions = [Suggestion]()
        if common.isEmpty && rows.count >= 2 {
            var remaining = 96
            for n in groups.indices {
                if Task.isCancelled { return nil }
                let other = rows.indices.filter { $0 != n }
                guard let neighbor = other.first else { continue }
                let shared = rows[neighbor].matches.filter { m in
                    other.allSatisfy { i in rows[i].matches.contains { $0.ar == m.ar } }
                }
                guard !shared.isEmpty else { continue }
                for word in groups[n] where accepted[word.id] == nil && !word.conflict {
                    for variant in word.alternatives where variant != word.full {
                        remaining -= 1
                        // Do not claim to have ranked a partially searched set.
                        if remaining < 0 { return Study(lines: rows, common: common, suggestions: [], repeatedEnding: ending) }
                        guard let merged = ArabicMarks.merge(word.source, variant, carrier: nil),
                              merged.full.utf8.elementsEqual(variant.utf8),
                              let candidate = line(n, replacing: word.id, with: variant) else { continue }
                        let fits = candidate.matches.filter { m in shared.contains { $0.ar == m.ar } }
                        if !fits.isEmpty {
                            suggestions.append(Suggestion(id: word.id, reading: variant,
                                                          preview: candidate.text, fits: fits))
                        }
                    }
                }
            }
        }
        return Study(lines: rows, common: common, suggestions: suggestions, repeatedEnding: ending)
    }
}
