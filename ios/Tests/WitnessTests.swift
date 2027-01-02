import Foundation
import XCTest

final class WitnessTests: XCTestCase {
    private static let index = ArabicWitness.shared

    private func resource(_ name: String, _ ext: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.main.url(forResource: name, withExtension: ext))
        return try Data(contentsOf: url)
    }

    private func rule(_ id: String) throws -> ArabicWitness.Passage {
        try XCTUnwrap(Self.index.lookup("").rules.first { $0.id == id })
    }

    private func bare(_ text: String) -> String {
        String(text.unicodeScalars.filter { !ArabicWitness.Word.isMark($0) })
    }

    func testSourceToRuleAndRuleToSource() throws {
        let report = Self.index.lookup("")
        XCTAssertTrue(report.hasNotes)
        XCTAssertTrue(report.hasQuran)
        XCTAssertEqual(report.rules.count, 84)
        for passage in report.rules {
            let note = try XCTUnwrap(passage.note)
            XCTAssertFalse(note.argument.ar.isEmpty)
            XCTAssertFalse(note.argument.en.isEmpty)
            let found = Self.index.lookup(passage.text)
            let match = try XCTUnwrap(found.matches.first { $0.passage.id == passage.id && $0.complete }, passage.id)
            XCTAssertEqual(match.inputLocus, passage.locus)
            XCTAssertEqual(match.sourceRange, match.inputRange)
            XCTAssertTrue(match.conflicts.isEmpty, passage.id)
            XCTAssertFalse(match.folded)
            XCTAssertFalse(found.truncated)
        }
    }

    func testNumberedGrammarUsesAllVerifiedPositionsAndNeverShiftsAfterSpellingGaps() throws {
        let grammar = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let reference = try resource("tanzil-plain", "txt")
        var seen = 0, assigned = 0, alternate = 0
        var missing = [String]()
        let rows = String(decoding: reference, as: UTF8.self).split(whereSeparator: \.isNewline)
        for line in rows where line.first?.isNumber == true {
            let fields = line.split(separator: "|")
            let verse = try XCTUnwrap(Self.index.verse(chapter: try XCTUnwrap(Int(fields[0])),
                                                       number: try XCTUnwrap(Int(fields[1]))))
            let words = try XCTUnwrap(grammar.words(in: verse))
            XCTAssertEqual(verse.words.count, words.count, verse.id)
            seen += words.count
            for (index, word) in words.enumerated() {
                guard let word else { missing.append(verse.id + "." + String(index+1)); continue }
                assigned += 1
                if word.parts.contains(where: { $0.part == "Other_i3rab" }) { alternate += 1 }
                if word.position != index || word.verseID != verse.id || word.parts.isEmpty ||
                   word.sourceID < 1 || word.sourceID > 77_797 {
                    XCTFail("Invalid alignment at " + verse.id)
                }
            }
        }
        XCTAssertEqual(seen, 77_800)
        XCTAssertEqual(assigned, 77_797)
        XCTAssertEqual(missing, ["5:31.14","17:32.3","39:56.5"])
        XCTAssertGreaterThan(alternate, 1_600)
        let split = try XCTUnwrap(Self.index.verse(chapter: 2, number: 181))
        let pieces = try XCTUnwrap(grammar.words(in: split))
        XCTAssertEqual(pieces[2]?.sourceID, 3305)
        XCTAssertEqual(pieces[3]?.sourceID, 3305)
        XCTAssertEqual(pieces[2]?.primary.role, "ADV_TIME")
        XCTAssertEqual(pieces[3]?.primary.role, "COMPL")
        XCTAssertEqual(pieces[4]?.sourceID, 3306)
        let spelling = try XCTUnwrap(Self.index.verse(chapter: 17, number: 32))
        let exception = try XCTUnwrap(grammar.words(in: spelling))
        XCTAssertNil(exception[2])
        XCTAssertEqual(exception[3]?.sourceID, 36603)
    }

    func testGrammarReferenceRequiresAnExactIsolatedWordAndNeverChangesAReading() throws {
        let grammar = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let verse = try XCTUnwrap(Self.index.verse(chapter: 35, number: 28))
        let source = "  «" + bare(verse.text) + "»"
        let text = try XCTUnwrap(engine.analyze(source))
        let occurrence = try XCTUnwrap(grammar.entries(in: text))
        let object = try XCTUnwrap(occurrence[text.words[9].id])
        let subject = try XCTUnwrap(occurrence[text.words[12].id])
        XCTAssertEqual(object.primary.role, "OBJ")
        XCTAssertEqual(object.primary.mode, "ACCUSATIVE")
        XCTAssertEqual(object.primary.sign, "FATHA")
        XCTAssertEqual(try XCTUnwrap(grammar.label(object.primary.role)).ar, "مفعول به")
        XCTAssertEqual(subject.primary.role, "AGNT")
        XCTAssertEqual(subject.primary.mode, "NOMINATIVE")
        XCTAssertEqual(subject.primary.sign, "DHAMMA")
        XCTAssertEqual(try XCTUnwrap(grammar.label(subject.primary.role)).en, "Verb subject")
        XCTAssertEqual(text.forms.full, "  «" + verse.text + "»")
        XCTAssertNil(grammar.entries(in: try XCTUnwrap(engine.analyze("📚 " + source))))
        let repeated = try XCTUnwrap(engine.analyze("إياك نعبد وإياك نستعين"))
        let entries = try XCTUnwrap(grammar.entries(in: repeated))
        XCTAssertEqual(entries[repeated.words[0].id]?.sourceID, 14)
        XCTAssertEqual(entries[repeated.words[2].id]?.sourceID, 16)
        XCTAssertEqual(entries[repeated.words[2].id]?.parts.first?.part, "Prefix")
        XCTAssertEqual(entries[repeated.words[2].id]?.primary.mode, "LOCAL_ACCUSATIVE")
        for input in ["جاء الطالب", "كل نفس ذائقة الموت", "فبأي آلاء ربكما تكذبان",
                      "قال إياك نعبد وإياك نستعين", "إيـاك نعبد وإياك نستعين",
                      "إياك نعبدُ وإياكَ نَستعينَ", "إياك نعبد، وإياك نستعين"] {
            XCTAssertNil(grammar.entries(in: try XCTUnwrap(engine.analyze(input))), input)
        }
    }

    func testGrammarReferenceFailsClosedOnMissingOrAlteredMaterials() throws {
        let data = try resource("VerseGrammar", "json")
        let credit = try resource("MASAQ-LICENSE", "txt")
        XCTAssertNotNil(ArabicVerseGrammar(data: data, credit: credit))
        XCTAssertNil(ArabicVerseGrammar(data: nil, credit: credit))
        XCTAssertNil(ArabicVerseGrammar(data: data, credit: nil))
        XCTAssertNil(ArabicVerseGrammar(data: data, credit: credit + Data([0])))
        var changed = data
        changed[changed.count/2] ^= 1
        XCTAssertNil(ArabicVerseGrammar(data: changed, credit: credit))
        let grammar = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let v = try XCTUnwrap(Self.index.verse(chapter: 1, number: 5))
        let mismatch = ArabicWitness.Passage(id: "1:5", text: v.text + " ", words: v.words, note: nil, isVerse: true)
        XCTAssertNil(grammar.words(in: mismatch))
        XCTAssertNil(grammar.words(in: try rule("bukhari.1")))
    }

    func testEveryNumberedVerseRetainsItsVerbatimReading() throws {
        let contents = String(decoding: try resource("tanzil-plain", "txt"), as: UTF8.self)
        let lines = contents.split(whereSeparator: \.isNewline).filter { $0.first?.isNumber == true }
        XCTAssertEqual(lines.count, 6236)
        let heading = try XCTUnwrap(lines.first?.split(separator: "|").last)
        var words = 0
        for line in lines {
            let fields = line.split(separator: "|")
            let chapter = try XCTUnwrap(Int(fields[0]))
            let number = try XCTUnwrap(Int(fields[1]))
            let verse = try XCTUnwrap(Self.index.verse(chapter: chapter, number: number))
            let content = number == 1 && chapter != 1 && chapter != 9
                ? fields[2].dropFirst(heading.count + 1) : fields[2]
            XCTAssertTrue(verse.text.utf8.elementsEqual(content.utf8), verse.id)
            words += verse.words.count
        }
        XCTAssertEqual(words, 77800)
        XCTAssertNil(Self.index.verse(chapter: 1, number: 8))
        XCTAssertNil(Self.index.verse(chapter: 0, number: 1))
    }

    func testVerbatimVerseNeedsNoInferenceOrAttribution() throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let model = try XCTUnwrap(ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin")))
        for (chapter, number) in [(2, 1), (2, 134), (7, 1), (55, 13)] {
            let verse = try XCTUnwrap(Self.index.verse(chapter: chapter, number: number))
            for text in [verse.text, "﴿" + verse.text + "﴾"] {
                let report = Self.index.lookup(text)
                XCTAssertTrue(report.verbatimVerse)
                XCTAssertTrue(report.protectedWords.isEmpty)
                XCTAssertFalse(report.matches.contains { $0.confirmed && !$0.embedded })
                let result = try XCTUnwrap(engine.analyze(text, scorer: model))
                XCTAssertTrue(result.forms.full.utf8.elementsEqual(text.utf8), verse.id)
                XCTAssertTrue(result.words.allSatisfy { !$0.protected })
            }
        }
        for text in ["المؤلف", "قال الم", "المُ", "فبأي آلاء ربكما تكذبان"] {
            XCTAssertFalse(Self.index.lookup(text).verbatimVerse)
        }
    }

    func testLongDocumentKeepsWitnessOffsetsAcrossAWindow() throws {
        let passage = try rule("35:28")
        let prefix = String(repeating: "٠ ", count: 2020)
        let text = prefix + passage.text + "، تم"
        let hit = try XCTUnwrap(Self.index.lookup(text).matches.first { $0.passage.id == "35:28" })
        XCTAssertTrue(hit.embedded)
        XCTAssertEqual(hit.inputRange.location, prefix.utf16.count)
        XCTAssertEqual((text as NSString).substring(with: hit.inputRange), passage.text)
    }

    func testFatirGuardUsesOriginalOffsetsAndSuppliedMarkOrder() throws {
        let passage = try rule("35:28")
        let text = "﴿" + bare(passage.text) + "﴾"
        let result = Self.index.lookup(text)
        let match = try XCTUnwrap(result.matches.first { $0.passage.id == "35:28" })
        XCTAssertTrue(match.confirmed)
        XCTAssertFalse(match.embedded)
        XCTAssertEqual(result.protectedWords.count, 17)
        XCTAssertEqual(ArabicWitness.protectedReadings(in: text), result.protectedWords)
        XCTAssertEqual(result.protectedWords[(text as NSString).range(of: "العلماء").location], "الْعُلَمَاءُ")
        XCTAssertEqual(result.protectedWords[(text as NSString).range(of: "الله").location], "اللَّهَ")
        let typed = text.replacingOccurrences(of: "إنما", with: "إنَّمَا")
        let wordStart = try XCTUnwrap(ArabicWitness.Word.scan(typed).first { $0.bare == "إنما" }).range.location
        let completed = try XCTUnwrap(Self.index.lookup(typed).protectedWords[wordStart])
        XCTAssertTrue(completed.utf8.elementsEqual("إِنَّمَا".utf8))
    }

    func testConflictInEitherRoleStopsTheWholePassage() throws {
        let text = bare(try rule("35:28").text)
        for (word, wrong) in [("الله", "اللهُ"), ("العلماء", "العلماءَ"), ("العلماء", "العلماءُُ")] {
            let input = text.replacingOccurrences(of: word, with: wrong)
            let result = Self.index.lookup(input)
            let match = try XCTUnwrap(result.matches.first { $0.passage.id == "35:28" })
            let difference = try XCTUnwrap(match.conflicts.first)
            XCTAssertEqual(difference.typed, wrong)
            XCTAssertEqual((input as NSString).substring(with: difference.range), wrong)
            XCTAssertFalse(match.confirmed)
            XCTAssertTrue(result.protectedWords.isEmpty)
        }
    }

    func testFragmentsCompetingVersesAndOrthographyDoNotProtect() throws {
        let fragment = "إنما يخشى الله من عباده العلماء"
        let report = Self.index.lookup(fragment)
        let hit = try XCTUnwrap(report.matches.first { $0.passage.id == "35:28" })
        XCTAssertFalse(hit.complete)
        XCTAssertEqual((fragment as NSString).substring(with: try XCTUnwrap(hit.inputLocus)),
                       "يخشى الله من عباده العلماء")
        XCTAssertTrue(report.protectedWords.isEmpty)
        let repeated = Self.index.lookup("فبأي آلاء ربكما تكذبان")
        let verses = repeated.matches.filter { $0.complete && $0.passage.isVerse }
        XCTAssertEqual(verses.count, 31)
        XCTAssertTrue(verses.allSatisfy { $0.competing })
        XCTAssertTrue(repeated.protectedWords.isEmpty)
        let original = bare(try rule("35:28").text)
        for variant in [original.replacingOccurrences(of: "إنما", with: "انما"),
                        original.replacingOccurrences(of: "يخشى", with: "يخشي"),
                        original.replacingOccurrences(of: "إنما", with: "إنـما"),
                        original.replacingOccurrences(of: "يخشى", with: "يخشى،"),
                        original.replacingOccurrences(of: "يخشى", with: "يخشيه"),
                        original.replacingOccurrences(of: "يخشى", with: "يخش\u{200D}ى")] {
            let result = Self.index.lookup(variant)
            XCTAssertFalse(result.matches.contains { $0.passage.id == "35:28" && $0.confirmed })
            XCTAssertTrue(result.protectedWords.isEmpty)
        }
    }

    func testReportingFormulaNeverEntersTheTextOrPreviewOfANarration() throws {
        let other = try XCTUnwrap(try rule("bukhari.54").note?.reportingFormula)
        for key in ["bukhari.1", "bukhari.54", "muslim.2256a"] {
            let source = try rule(key)
            let lead = try XCTUnwrap(source.note?.reportingFormula)
            let unmarked = bare(source.text)
            let text = "🖋 " + lead + " «" + unmarked + "» ثم شرح المؤلف"
            let report = Self.index.lookup(text)
            let i = try XCTUnwrap(report.matches.firstIndex { $0.passage.id == key && $0.complete })
            let hit = report.matches[i]
            let leadRange = try XCTUnwrap(hit.reportingRange, key)
            XCTAssertEqual((text as NSString).substring(with: leadRange), lead)
            XCTAssertLessThan(NSMaxRange(leadRange), hit.inputRange.location)
            XCTAssertEqual((text as NSString).substring(with: hit.inputRange), unmarked)
            XCTAssertTrue(report.protectedWords.isEmpty)
            if let selected = report.preview(i, for: text, preserving: [:]) {
                XCTAssertTrue(selected.keys.allSatisfy { NSLocationInRange($0, hit.inputRange) })
            }
            XCTAssertFalse(Self.index.lookup(lead).matches.contains { $0.passage.id == key && $0.complete })
            let wrongLead = key == "bukhari.54" ? try XCTUnwrap(try rule("bukhari.1").note?.reportingFormula) : other
            for gap in [". ", "\n", " نص آخر ", " \u{2067} "] {
                let separated = Self.index.lookup(lead + gap + unmarked)
                XCTAssertTrue(separated.matches.allSatisfy { $0.reportingRange == nil })
            }
            let mixed = Self.index.lookup(wrongLead + " «" + unmarked + "»")
            XCTAssertTrue(mixed.matches.allSatisfy { $0.reportingRange == nil })
        }
    }

    func testReportedExceptionsNeverAuthorizeAnAutomaticChange() throws {
        for key in ["hisham.proximity","jinni.name","aqil.light"] {
            let source = try rule(key)
            let report = Self.index.lookup(source.text)
            let index = try XCTUnwrap(report.matches.firstIndex { $0.passage.id == key && $0.complete })
            XCTAssertTrue(report.protectedWords.isEmpty)
            XCTAssertNil(report.preview(index, for: source.text, preserving: [:]))
        }
        for key in ["hisham.proximity","4:70","4:162"] {
            let note = try XCTUnwrap(try rule(key).note)
            XCTAssertEqual(note.scope, .disputed)
            XCTAssertNotNil(note.alternative)
        }
        let phrase = "هذا كتاب طالب جديد"
        XCTAssertFalse(Self.index.lookup(phrase).matches.contains { $0.passage.id == "hisham.proximity" })
    }

    func testSeparateRecensionsAndCommentary() throws {
        for id in ["bukhari.1", "bukhari.54"] {
            let text = bare(try rule(id).text)
            let report = Self.index.lookup(text)
            XCTAssertEqual(report.matches.filter { $0.confirmed }.map { $0.passage.id }, [id])
            XCTAssertFalse(report.protectedWords.isEmpty)
            let embedded = "🖋️ قال الشارح «" + text + "» وهذا تعليقه"
            let context = Self.index.lookup(embedded)
            let hit = try XCTUnwrap(context.matches.first { $0.passage.id == id })
            XCTAssertTrue(hit.embedded)
            XCTAssertEqual((embedded as NSString).substring(with: hit.inputRange), text)
            XCTAssertTrue(context.protectedWords.isEmpty)
        }
        XCTAssertTrue(Self.index.lookup("حدثنا الحميدي عبد الله بن الزبير").matches.allSatisfy { !$0.passage.id.hasPrefix("bukhari") })
        XCTAssertFalse(Self.index.lookup("إنما الأعمال بالنيات").matches.contains { $0.confirmed })
        XCTAssertFalse(Self.index.lookup("إنما الأعمال بالنية").matches.contains { $0.confirmed })
    }

    func testNestedAndRepeatedCitationsKeepDistinctSpans() throws {
        let report = try rule("muslim.2256a")
        let text = "📖 " + report.text + "؛ " + report.text
        let matches = Self.index.lookup(text).matches
        let outer = matches.filter { $0.passage.id == report.id && $0.complete }
        let inner = matches.filter { $0.passage.id == "labid.muslim" && $0.complete }
        XCTAssertEqual(outer.count, 2)
        XCTAssertEqual(inner.count, 2)
        for (a, b) in zip(outer, inner) {
            XCTAssertGreaterThan(b.inputRange.location, a.inputRange.location)
            XCTAssertEqual(NSMaxRange(b.inputRange), NSMaxRange(a.inputRange))
            XCTAssertEqual(bare((text as NSString).substring(with: try XCTUnwrap(b.inputLocus))), "ما خلا الله")
        }
        XCTAssertTrue(Self.index.lookup(text).protectedWords.isEmpty)
    }

    func testExceptionsNeverApplyToOrdinaryProse() throws {
        let competing = try XCTUnwrap(rule("3:7").note)
        XCTAssertEqual(competing.scope, .disputed)
        XCTAssertNotNil(competing.alternative)
        XCTAssertTrue(competing.argument.ar.contains("مبتدأ"))
        XCTAssertTrue(competing.alternative?.ar.contains("معطوفةً مرفوعةً") == true)
        XCTAssertEqual(try rule("sibawayh.poetry").note?.scope, .poetic)
        XCTAssertNotNil(try rule("sibawayh.poetry").note?.alternative)
        XCTAssertNotNil(try rule("ajurrum.opening").note?.alternative)
        XCTAssertEqual(try rule("maydani.2725").note?.scope, .fixed)
        for text in ["كتب الطالب الدرس", "ضيعتَ كتابك", "قلما يدوم وصال", "علم",
                     try rule("sibawayh.poetry").text, try rule("maydani.2725").text] {
            XCTAssertTrue(Self.index.lookup(text).protectedWords.isEmpty)
        }
        let wrong = Self.index.lookup("الصيف ضيعتَ اللبن")
        XCTAssertTrue(wrong.matches.contains { $0.passage.id == "maydani.2725" && !$0.conflicts.isEmpty })
    }

    func testCorruptMissingAndOversizeFailClosed() throws {
        let missing = ArabicWitness.Index(notes: nil, verses: nil).lookup("إنما الأعمال بالنيات")
        XCTAssertFalse(missing.hasNotes)
        XCTAssertFalse(missing.hasQuran)
        XCTAssertTrue(missing.matches.isEmpty)
        let pack = try resource("Witnesses", "json")
        let verses = try resource("tanzil-plain", "txt")
        let changed = String(decoding: pack, as: UTF8.self).replacingOccurrences(of: "bukhari.1", with: "bukhari.2")
        let invalid = ArabicWitness.Index(notes: Data(changed.utf8), verses: Data(verses.dropFirst(20)))
        let report = invalid.lookup("إنما الأعمال بالنيات")
        XCTAssertFalse(report.hasNotes)
        XCTAssertFalse(report.hasQuran)
        XCTAssertTrue(report.rules.isEmpty)
        let notesOnly = ArabicWitness.Index(notes: pack, verses: nil).lookup("")
        XCTAssertTrue(notesOnly.hasNotes)
        XCTAssertFalse(notesOnly.hasQuran)
        XCTAssertFalse(notesOnly.rules.contains { $0.isVerse })
        let long = Self.index.lookup(String(repeating: "ع", count: 4_097))
        XCTAssertTrue(long.truncated)
        XCTAssertTrue(long.protectedWords.isEmpty)
    }

    func testChooseAReferenceForOneExcerptWithoutAttributingIt() throws {
        let excerpt = "كل نفس ذائقة الموت"
        let text = "📚 «" + excerpt + "»؛ ثم «" + excerpt + "»"
        let report = Self.index.lookup(text)
        XCTAssertTrue(report.protectedWords.isEmpty)
        let matches = report.matches.indices.filter { report.matches[$0].passage.id == "3:185" }
        XCTAssertEqual(matches.count, 2)
        let second = try XCTUnwrap(matches.last)
        let found = report.matches[second]
        XCTAssertTrue(found.competing && found.embedded && !found.confirmed)
        let choice = try XCTUnwrap(report.preview(second, for: text, preserving: [:]))
        let expected = found.passage.words.prefix(4).map(\.raw)
        let offsets = ArabicWitness.Word.scan(text).suffix(4).map(\.range.location)
        XCTAssertEqual(choice.keys.sorted(), offsets)
        XCTAssertEqual(offsets.compactMap { choice[$0] }, expected)
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let original = try XCTUnwrap(engine.analyze(text))
        let selected = try XCTUnwrap(engine.analyze(text, choices: choice))
        XCTAssertEqual(selected.words.suffix(4).map(\.full), expected)
        XCTAssertEqual(original.words.prefix(4).map(\.full), selected.words.prefix(4).map(\.full))
        XCTAssertTrue(selected.words.allSatisfy { !$0.protected })
        XCTAssertTrue(text.utf8.elementsEqual(selected.forms.raw.utf8))
        XCTAssertTrue(selected.forms.full.hasSuffix("«" + expected.joined(separator: " ") + "»"))
        XCTAssertEqual(try XCTUnwrap(engine.analyze(text, choices: [:])).forms.full, original.forms.full)
        XCTAssertNil(report.preview(second, for: text + " ", preserving: [:]))
        XCTAssertNil(report.preview(-1, for: text, preserving: [:]))
        XCTAssertNil(report.preview(report.matches.count, for: text, preserving: [:]))
        XCTAssertNil(report.preview(second, for: text, preserving: choice))
        let clash = [try XCTUnwrap(offsets.first): "كُلْ"]
        XCTAssertNil(report.preview(second, for: text, preserving: clash))
        let other = try XCTUnwrap(ArabicWitness.Word.scan(text).first)
        let retained = try XCTUnwrap(report.preview(second, for: text, preserving: [other.range.location: other.raw]))
        XCTAssertEqual(retained[other.range.location], other.raw)
    }

    func testReferenceChoiceRetainsTypedOrderOrRejectsTheWholeSpan() throws {
        let bareText = "كل نفس ذائقة الموت"
        let order = "كُلُّ نفس ذائقة الموت"
        let report = Self.index.lookup(order)
        let target = try XCTUnwrap(report.matches.indices.first { report.matches[$0].passage.id == "3:185" })
        let map = try XCTUnwrap(report.preview(target, for: order, preserving: [:]))
        XCTAssertTrue(try XCTUnwrap(map[0]).utf8.elementsEqual("كُلُّ".utf8))
        XCTAssertNil(report.preview(target, for: "كُلُّ نفس ذائقة الموت", preserving: [:]))
        for changed in ["كُلْ نفس ذائقة الموت", "كل نفس ذائقه الموت", "كل نفس، ذائقة الموت",
                        bareText.replacingOccurrences(of: "نفس", with: "نفسٍٍ")] {
            let r = Self.index.lookup(changed)
            let i = try XCTUnwrap(r.matches.indices.first { r.matches[$0].passage.id == "3:185" })
            XCTAssertNil(r.preview(i, for: changed, preserving: [:]))
        }
        let numbered = try XCTUnwrap(Self.index.verse(chapter: 35, number: 28))
        let all = bare(numbered.text)
        let whole = Self.index.lookup(all)
        XCTAssertFalse(whole.protectedWords.isEmpty)
        XCTAssertTrue(whole.matches.indices.allSatisfy { whole.preview($0, for: all, preserving: [:]) == nil })
        let repeated = "فبأي آلاء ربكما تكذبان"
        let many = Self.index.lookup(repeated)
        let variants = many.matches.indices.filter { many.matches[$0].complete && many.matches[$0].passage.isVerse }
        XCTAssertEqual(variants.count, 31)
        for i in variants {
            let passage = many.matches[i].passage
            let selected = try XCTUnwrap(many.preview(i, for: repeated, preserving: [:]), passage.id)
            XCTAssertEqual(selected.keys.sorted().compactMap { selected[$0] }, passage.words.map(\.raw))
            XCTAssertFalse(many.matches[i].confirmed)
        }
        XCTAssertTrue(many.protectedWords.isEmpty)
    }

    func testRoleAndCaseInTheSourceMayBelongToDifferentReadings() throws {
        let grammar = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let verse = try XCTUnwrap(Self.index.verse(chapter: 20, number: 23))
        let words = try XCTUnwrap(grammar.words(in: verse))
        let label = try XCTUnwrap(words[3]?.primary)
        XCTAssertEqual(label.role, "OBJ")
        XCTAssertEqual(label.mode, "GENITIVE")
        XCTAssertEqual(label.sign, "IMP_KASRA")
        XCTAssertTrue(label.needsReview)
        let example = try rule("20:23")
        let note = try XCTUnwrap(example.note)
        XCTAssertEqual(note.scope.rawValue, "disputed")
        XCTAssertEqual(note.locus, [2, 4])
        XCTAssertTrue(note.argument.ar.contains("نعت"))
        XCTAssertTrue(note.argument.en.contains("genitive"))
        XCTAssertTrue(note.alternative?.ar.contains("مفعولًا به ثانيًا") == true)
        XCTAssertTrue(note.alternative?.en.contains("accusative") == true)
        XCTAssertEqual(note.analysisReference, "https://shamela.ws/book/86/1372")
        XCTAssertTrue(example.text.utf8.elementsEqual(verse.text.utf8))
        let fatir = try XCTUnwrap(Self.index.verse(chapter: 35, number: 28))
        let clear = try XCTUnwrap(grammar.words(in: fatir))
        XCTAssertFalse(try XCTUnwrap(clear[9]?.primary).needsReview)
        XCTAssertFalse(try XCTUnwrap(clear[12]?.primary).needsReview)
    }

    func testConcordanceCountsOccurrencesAndPartsSeparately() throws {
        let g = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let all = try g.search(.init(), limit: 7)
        XCTAssertEqual(all.total, 77_797)
        XCTAssertEqual(all.segmentCount, 157_668)
        XCTAssertEqual(all.rows.count, 7)
        XCTAssertEqual(all.rows.first?.id, "1:1:1")
        XCTAssertEqual(all.rows.last?.id, "1:2:3")
        let expected: [([ArabicVerseGrammar.Field: String], Int, Int)] = [
            ([.role: "COGN"], 416, 416),
            ([.role: "PURP"], 69, 69),
            ([.role: "COMIT"], 9, 9),
            ([.mode: "ACCUSATIVE", .sign: "KASRA"], 555, 560),
            ([.role: "OBJ", .mode: "ACCUSATIVE", .sign: "KASRA"], 334, 336),
            ([.mode: "GENITIVE", .sign: "FATHA_DIPTOTE"], 342, 342),
            ([.mode: "JUSSIVE", .sign: "DEL_VOWEL"], 197, 197),
            ([.mode: "JUSSIVE", .sign: "DEL_NUN"], 574, 580),
            ([.part: "Other_i3rab"], 1_702, 2_740),
            ([.part: "Suffix"], 34_908, 38_844)
        ]
        for (filters, count, segments) in expected {
            let page = try g.search(.init(filters: filters))
            XCTAssertEqual(page.total, count, "\(filters)")
            XCTAssertEqual(page.segmentCount, segments)
            XCTAssertEqual(page.rows.count, min(count, 20))
            XCTAssertEqual(Set(page.rows.map(\.id)).count, page.rows.count)
        }
    }

    func testConcordanceNeverBorrowsAFeatureFromAnotherSegment() throws {
        let g = try XCTUnwrap(ArabicVerseGrammar.bundled)
        // Six words have each label somewhere, just one has both on one part.
        let hits = try g.search(.init(filters: [.role: "OBJ", .mode: "GENITIVE"]))
        XCTAssertEqual(hits.total, 1)
        let one = try XCTUnwrap(hits.rows.first)
        XCTAssertEqual(one.id, "20:23:4")
        XCTAssertEqual(one.entry.sourceID, 40_458)
        XCTAssertEqual(one.segments, [1])
        XCTAssertTrue(one.entry.parts[1].needsRoleReview)
        XCTAssertFalse(one.entry.parts[1].needsMarkerReview)
        let flags = try g.search(.init(review: .role), limit: 80)
        XCTAssertEqual(flags.segmentCount, 55)
        XCTAssertTrue(flags.rows.contains { $0.id == one.id })
        for row in flags.rows {
            XCTAssertTrue(row.segments.allSatisfy { row.entry.parts[$0].needsRoleReview })
        }
        let prefixes = try g.search(.init(filters: [.part: "Prefix", .role: "OBJ"]), limit: 60)
        XCTAssertEqual(prefixes.total, 29)
        XCTAssertTrue(prefixes.rows.allSatisfy { row in
            row.segments.allSatisfy { row.entry.parts[$0].part == "Prefix" && row.entry.parts[$0].role == "OBJ" }
        })
    }

    func testConcordanceRespectsWrittenMarksAndWholeWords() throws {
        let g = try XCTUnwrap(ArabicVerseGrammar.bundled)
        for (raw, count) in [("مِن", 2_366), ("مِنْ", 1_673), ("مَن", 397), ("من", 2_763),
                             ("مـن", 2_763), ("مَنَّ", 4), ("مِنَّ", 0), ("مِنْْ", 0),
                             ("علم", 60), ("العلم", 28), ("الْعِلْمَ", 10), ("  إياك  ", 1)] {
            let result = try g.search(.init(word: raw))
            XCTAssertEqual(result.total, count, raw)
            for row in result.rows {
                XCTAssertEqual(row.entry.verseID, row.passage.id)
                XCTAssertTrue(row.passage.words.indices.contains(row.entry.position))
                XCTAssertFalse(row.segments.isEmpty)
            }
        }
        let reference = try g.search(.init(filters: [.role: "OBJ"], word: "ايـاك"))
        XCTAssertEqual(reference.rows.map(\.id), ["1:5:1"])
        XCTAssertTrue(try g.search(.init(word: "وإياك")).rows.contains { $0.id == "1:5:3" })
        for raw in ["في البيت", "من!", "من1", "مـن\u{200f}", "ـ", String(repeating:"م", count: 129)] {
            XCTAssertThrowsError(try g.search(.init(word: raw)), raw)
        }
    }

    func testConcordancePagesByVerseOrderAndSkipsUnassignedPositions() throws {
        let g = try XCTUnwrap(ArabicVerseGrammar.bundled)
        let query = ArabicVerseGrammar.Query(filters: [.mode: "ACCUSATIVE", .sign: "KASRA"])
        var ids = [String](), matches = 0, last = 0
        for offset in stride(from: 0, to: 555, by: 61) {
            let page = try g.search(query, offset: offset, limit: 61)
            XCTAssertEqual(page.total, 555)
            XCTAssertEqual(page.rows.count, min(61, 555-offset))
            for hit in page.rows {
                let word = hit.entry
                let parts = hit.segments.map { word.parts[$0] }
                XCTAssertTrue(parts.allSatisfy { $0.mode == "ACCUSATIVE" && $0.sign == "KASRA" })
                let ref = hit.passage.id.split(separator: ":").compactMap { Int($0) }
                let order = (ref[0]*1_000+ref[1])*1_000 + word.position
                XCTAssertGreaterThan(order, last)
                last = order
                if hit.id == "35:41:4" { XCTAssertEqual(hit.segments, [1, 3]) }
                matches += parts.count
                ids.append(hit.id)
            }
        }
        XCTAssertEqual(ids.first, "2:25:5")
        XCTAssertEqual(ids.last, "103:3:5")
        XCTAssertEqual(Set(ids).count, 555)
        XCTAssertEqual(matches, 560)
        XCTAssertTrue(try g.search(query, offset: 555).rows.isEmpty)
        for (word, name) in [("ويلتى", "5:31:14"), ("الزنى", "17:32:3"), ("حسرتى", "39:56:5")] {
            XCTAssertFalse(try g.search(.init(word: word), limit: 100).rows.contains { $0.id == name })
        }
        let pair = try g.search(.init(), offset: 3304, limit: 2)
        XCTAssertEqual(pair.rows.map(\.id), ["2:181:3", "2:181:4"])
        XCTAssertEqual(pair.rows.map(\.entry.sourceID), [3305, 3305])
    }

    func testConcordanceRejectsInvalidFiltersAndCancellation() async throws {
        let g = try XCTUnwrap(ArabicVerseGrammar.bundled)
        for (key, value) in [(ArabicVerseGrammar.Field.sign, "OBJ"), (.role, ""), (.mode, "DAILY")] {
            XCTAssertThrowsError(try g.search(.init(filters: [key: value])))
        }
        for field in ArabicVerseGrammar.Field.allCases {
            let labels = g.codes(for: field)
            XCTAssertFalse(labels.isEmpty)
            XCTAssertEqual(Set(labels).count, labels.count)
            XCTAssertTrue(labels.allSatisfy { g.label($0)?.ar.isEmpty == false && g.label($0)?.en.isEmpty == false })
        }
        for n in [0, -1, 101, Int.max] { XCTAssertThrowsError(try g.search(.init(), limit: n)) }
        for n in [-1, Int.max] { XCTAssertThrowsError(try g.search(.init(), offset: n)) }
        let run = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return try g.search(.init(word: "من"))
        }
        do { _ = try await run.value; XCTFail("A cancelled search returned a partial page") }
        catch is CancellationError { }
    }

}
