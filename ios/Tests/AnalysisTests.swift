import CoreText
import Foundation
import XCTest

final class AnalysisTests: XCTestCase {
    private func engine() throws -> TashkeelEngine {
        try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
    }

    func testTatweelPreservesOneWordAndItsGrammaticalCarrier() throws {
        let engine = try engine()
        let text = "ABC 👁️ جاء الطـالــب، رأيت الطـالــب. في كِتـابـه!"
        let a = try XCTUnwrap(engine.analyze(text))
        XCTAssertEqual(a.forms.raw, text)
        XCTAssertEqual(a.words.map(\.source), ["جاء", "الطـالــب", "رأيت", "الطـالــب", "في", "كِتـابـه"])
        XCTAssertEqual(a.forms.endings, "ABC 👁️ جاءَ الطـالــبُ، رأيتُ الطـالــبَ. في كِتـابِـه!")
        let object = try XCTUnwrap(a.words.last)
        XCTAssertEqual(object.carrierCluster, "بِ")
        XCTAssertEqual(object.finalCluster, "هِ")
        XCTAssertEqual(object.parts.joined(), object.full)
        XCTAssertEqual(object.parts.last, "هِ")
        let occurrences = a.words.filter { $0.source == "الطـالــب" }
        XCTAssertEqual(occurrences.map(\.decision.role), ["فاعل","مفعول به"])
        for word in a.words {
            XCTAssertEqual((text as NSString).substring(with: word.range), word.source)
        }
        for mode in VowelMode.allCases {
            XCTAssertTrue(a.forms.text(for: mode).unicodeScalars.filter { !EngineGlyph.isMark($0) }
                .elementsEqual(text.unicodeScalars.filter { !EngineGlyph.isMark($0) }))
        }
        let keyboard = try XCTUnwrap(engine.keyboardForms(for: "في كتـابه"))
        XCTAssertEqual(keyboard.full, "فِي كِتَـابِهِ")
        XCTAssertEqual(keyboard.endings, "في كتـابِه")
    }

    func testTatweelCannotMigrateDuringReviewOrConfirmAQuote() throws {
        let engine = try engine()
        let text = "العـلم، العـلم"
        let a = try XCTUnwrap(engine.analyze(text))
        let w = try XCTUnwrap(a.words.last)
        XCTAssertEqual(w.source, "العـلم")
        let alternate = try XCTUnwrap(w.alternatives.first(where: { $0 != w.full }))
        XCTAssertTrue(alternate.contains("ـ"))
        let b = try XCTUnwrap(engine.analyze(text, choices: [w.id:alternate]))
        XCTAssertEqual(b.words.first?.full, a.words.first?.full)
        XCTAssertEqual(b.words.last?.full, alternate)
        XCTAssertEqual(b.forms.raw, text)
        let bad = try XCTUnwrap(engine.analyze(text, choices: [w.id:"الـعَلَمُ"]))
        XCTAssertEqual(bad.words.last?.full, w.source)
        XCTAssertTrue(bad.words.last?.conflict == true)
        let damaged = try XCTUnwrap(engine.analyze("كتـُابه، طالب"))
        XCTAssertEqual(damaged.words.first?.full, "كتـُابه")
        XCTAssertTrue(damaged.partial)
        let quote = "قل هــو الله أحد"
        XCTAssertTrue(ArabicWitness.shared.lookup(quote).protectedWords.isEmpty)
        XCTAssertFalse(try XCTUnwrap(engine.analyze(quote)).words.contains(where: \.protected))
    }

    func testReviewFindsEveryOccurrenceAndKeepsTheTwoSensesSeparate() throws {
        let text = "رفع الحارس العلم، ثم طلب الطالب العلم، المعلم قال المدرسة."
        let a = try XCTUnwrap(try engine().analyze(text))
        for term in ["العِلْم", "  العـلم  ", "العَلَم"] {
            let hits = a.reviewIndices(matching: term, all: true)
            XCTAssertEqual(hits.count, 2)
            XCTAssertTrue(a.context(at: try XCTUnwrap(hits.first)).contains("رفع الحارس العلم"))
            XCTAssertTrue(a.context(at: try XCTUnwrap(hits.last)).contains("طلب الطالب العلم"))
            XCTAssertNotEqual(hits.first, hits.last)
        }
        XCTAssertTrue(a.reviewIndices(matching:"علم", all:true).isEmpty)
        XCTAssertTrue(a.reviewIndices(matching:"العلم xyz", all:true).isEmpty)
        XCTAssertEqual(a.reviewIndices(matching:"المدرسه", all:true).count, 1)
        XCTAssertEqual(a.reviewIndices(matching:"", all:true).count, a.words.count)
        XCTAssertTrue(a.reviewIndices(matching:"", all:false).allSatisfy { i in
            let w = a.words[i]
            return w.conflict || w.limitedContext || w.decision.uncertain || !w.alternatives.isEmpty
        })
        XCTAssertEqual(ArabicMarks.describe("بِ", arabic:true), "كسرة")
        XCTAssertEqual(ArabicMarks.describe("هُ", arabic:false), "Damma")
        XCTAssertEqual(ArabicMarks.describe("تٍّ", arabic:true), "شدّة وكسرتان")
        XCTAssertEqual(ArabicMarks.describe("ا", arabic:true), "بلا حركة مكتوبة")
    }

    func testSearchForWitnessTextUsesWordBoundariesAndKeepsAllMatches() {
        let phrase = "وذكر إعراب الفتى في المدرسة"
        XCTAssertTrue(ArabicWitness.matches("اعراب الفتي", in: phrase))
        XCTAssertTrue(ArabicWitness.matches("الـمَدْرَسه", in: phrase))
        XCTAssertFalse(ArabicWitness.matches("عرب", in: phrase))
        XCTAssertFalse(ArabicWitness.matches("مدرس", in: phrase))
        XCTAssertTrue(ArabicWitness.matches("FRAME", in:"Reference frame"))
        XCTAssertTrue(ArabicWitness.matches("2:133", in:"2:133"))
    }

    func testReferenceCommentaryIsBoundToItsOwnUnambiguousLocus() throws {
        let engine = try engine()
        for id in ["1:5","3:7","35:28","36:39"] {
            let source = try XCTUnwrap(ArabicWitness.shared.illustration(id))
            let words = try XCTUnwrap(source.note).locus
            let input = String(source.text.unicodeScalars.filter { !ArabicWitness.Word.isMark($0) })
            let result = try XCTUnwrap(engine.analyze("«" + input + "»"))
            let linked = result.words.filter { result.commentary(for: $0) != nil }
            XCTAssertEqual(linked.count, words[1]-words[0], id)
            for word in linked {
                XCTAssertTrue(word.protected)
                XCTAssertEqual(result.commentary(for: word)?.id, id)
                XCTAssertTrue(word.illustrations.isEmpty)
            }
            if id == "3:7" {
                XCTAssertNotNil(result.commentary(for: try XCTUnwrap(linked.first))?.note?.alternative)
            }
            let embedded = try XCTUnwrap(engine.analyze("مثال «" + input + "» آخر"))
            XCTAssertTrue(embedded.words.allSatisfy { embedded.commentary(for: $0) == nil })
        }
        for text in ["إِيَّاكِ نعبد وإياك نستعين", "إياك نعبد", "إياك والأسد", "ما الطالب إلا مجتهد"] {
            let report = try XCTUnwrap(engine.analyze(text))
            XCTAssertTrue(report.words.allSatisfy { report.commentary(for: $0) == nil }, text)
        }
    }

    func testSeededMixedPassagesKeepEveryScalarOccurrenceAndAcceptedReading() throws {
        var seed: UInt64 = 20_261_230
        func draw(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int(seed >> 32) % count
        }
        let base = try engine()
        let selected = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf")
        let editor = try selected.map { try XCTUnwrap(TashkeelEngine.contextual(url: $0)) } ?? base
        let providers = try XCTUnwrap(ArabicProviders())
        let scorer = try XCTUnwrap(ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin")))
        let keyboard = ArabicProviders.keyboard()
        XCTAssertEqual(keyboard != nil, ArabicProviders.keyboardPin != nil)
        let vocabulary = ["ل", "على", "أحمد", "كِتابه", "الطــالب", "الْعِلْمَ", "الشْفق", "ضَمَّ",
                          "ضَمَّ", "كلمةً", "أَكْرِمْ", "لَا", "لا", "لأ", "لآ", "بِاسْمِ", "للزائرين",
                          "غدًا", "ء", "ﺍ", "گ", "ب\u{200C}", "د\u{200D}ر", "ا\u{0654}ن", "رَٰ", "القاضي",
                          "كَتَبَ", "الطالب", "الدرس", "مدرسته", "سُئِلَ", "البيت", "تـُجربة", "علم", "قَُ"]
        let gaps = [" ", "\t", "   ", "\u{a0}", "\u{202F}", "\n", "\r\n", "، ", "؟ ", "؛ ", " ﷺ ",
                    " ۝ ", " ﷲ ", " «س» ", " \u{2066}ABC 19\u{2069} ", " 👩🏽‍💻 ", "\u{200F}",
                    " ٤٢ / 17 ", " \u{2067}س\u{2069} ", "🙂", " \u{0651}", " … ", "ـ", "،", ""]
        func aligned(_ raw: String, _ proposed: String, completion: Bool = false) throws {
            XCTAssertEqual(raw.count, proposed.count)
            for (a, b) in zip(raw, proposed) {
                let original = Array(a.unicodeScalars)
                let output = Array(b.unicodeScalars)
                XCTAssertTrue(output.starts(with: original), "Source scalar lost or reordered")
                let generated = output.dropFirst(original.count)
                XCTAssertTrue(generated.allSatisfy(EngineGlyph.isMark))
                if !EngineGlyph.bases.contains(original[0]) || (completion && original.count > 1) {
                    XCTAssertTrue(generated.isEmpty)
                }
                if !generated.isEmpty {
                    XCTAssertEqual(Set(output).count, output.count)
                    XCTAssertLessThanOrEqual(output.filter(ArabicMarks.short).count, 1)
                    XCTAssertFalse(output.contains("ّ") && output.contains("ْ"))
                }
            }
        }
        func analyze(_ text: String, _ choices: [Int:String] = [:]) throws -> ArabicAnalysis {
            try XCTUnwrap(editor.analyze(text, choices: choices, scorer: scorer, sentence: providers.sentence,
                                         selection: providers.selection, syntax: providers.syntax))
        }
        for sample in 0..<96 {
            try autoreleasepool {
                var text = ""
                let count = sample == 0 ? 0 : sample == 1 ? 1 : 3+draw(10)
                for i in 0..<count {
                    if i != 0 { text += gaps[draw(gaps.count)] }
                    text += sample == 1 ? "ب" : vocabulary[draw(vocabulary.count)]
                }
                let result = try analyze(text)
                XCTAssertEqual(try analyze(text).forms, result.forms)
                XCTAssertTrue(result.forms.raw.utf8.elementsEqual(text.utf8))
                var priorEnd = 0, accepted = [Int:String]()
                for word in result.words {
                    XCTAssertGreaterThanOrEqual(word.id, priorEnd)
                    let source = (text as NSString).substring(with: word.range)
                    XCTAssertTrue(word.source.utf8.elementsEqual(source.utf8))
                    priorEnd = NSMaxRange(word.range)
                    accepted[word.id] = word.full
                }
                XCTAssertEqual(accepted.count, result.words.count)
                XCTAssertTrue(try analyze(text, accepted).forms.full.utf8.elementsEqual(result.forms.full.utf8))
                try aligned(text, result.completion, completion: true)
                let keys = try XCTUnwrap(base.keyboardForms(for: text, scorer: scorer, predictor: keyboard))
                for mode in VowelMode.allCases {
                    try aligned(text, result.forms.text(for: mode))
                    try aligned(text, keys.text(for: mode))
                }
            }
        }
    }

    func testRotatingWindowSeamsRetainGovernorsAndRepeatedWords() throws {
        let engine = try engine()
        for split in [58, 60, 62, 63, 64, 65, 66, 70, 127, 128, 129, 193, 257] {
            let text = String(repeating: "قلم ", count: split) + "في كتابه " + String(repeating: "قلم ", count: 75)
            let a = try XCTUnwrap(engine.analyze(text))
            XCTAssertEqual(a.words.count, split+77)
            XCTAssertTrue(a.partial)
            XCTAssertEqual(a.words[split].source, "في")
            XCTAssertEqual(a.words[split+1].source, "كتابه")
            XCTAssertEqual(a.words[split+1].governor, a.words[split].id)
            XCTAssertEqual(a.words[split+1].carrierCluster, "بِ")
            XCTAssertEqual(a.words[split+1].finalCluster, "هِ")
            XCTAssertEqual(a.words.filter { $0.source == "قلم" }.count, split+75)
            XCTAssertTrue(a.forms.full.unicodeScalars.filter { !EngineGlyph.isMark($0) }.elementsEqual(text.unicodeScalars))
        }
    }

    func testPassageLimitUsesOriginalUTF16BeforeAnyMarkIsInserted() throws {
        let engine = try engine()
        let maximum = 262_144
        let left = "كُتِبَ الدرس. 👨‍👧\u{2067}"
        let right = "\u{2069} في كـتابه"
        let room = maximum - left.utf16.count - right.utf16.count
        let padding = String(repeating: "📖", count: room / 2) + String(repeating: " ", count: room % 2)
        let source = left + padding + right
        XCTAssertEqual(source.utf16.count, maximum)
        let full = try XCTUnwrap(engine.analyze(source))
        XCTAssertTrue(full.forms.raw.utf8.elementsEqual(source.utf8))
        XCTAssertEqual(full.words.count, 4)
        XCTAssertEqual(full.words.last?.id, maximum - "كـتابه".utf16.count)
        XCTAssertEqual(full.words.last?.carrierCluster, "بِ")
        XCTAssertFalse(ArabicWitness.shared.lookup(source).truncated)
        for mode in VowelMode.allCases {
            let result = full.forms.text(for: mode)
            XCTAssertTrue(result.contains(padding))
            XCTAssertTrue(result.hasPrefix("كُتِبَ"))
        }
        XCTAssertTrue(engine.analyze(source + " ") == nil)
        XCTAssertTrue(engine.analyze(source + "📖") == nil)
        XCTAssertTrue(ArabicWitness.shared.lookup(source + " ").truncated)
        let oversizedWord = String(repeating: "س", count: maximum)
        let literal = try XCTUnwrap(engine.analyze(oversizedWord))
        XCTAssertTrue(literal.partial)
        XCTAssertEqual(literal.words.count, 1)
        XCTAssertTrue(literal.forms.full.utf8.elementsEqual(oversizedWord.utf8))
        XCTAssertNil(engine.keyboardForms(for: source))
    }

    func testCancelledPassageDoesNotReturnPartialText() async throws {
        let engine = try engine()
        let text = String(repeating: "كتب الطالب الدرس، ", count: 512)
        let job = Task.detached {
            withUnsafeCurrentTask { $0?.cancel() }
            return engine.analyze(text)
        }
        let interrupted = await job.value
        XCTAssertNil(interrupted)
        XCTAssertEqual(engine.analyze("في كتابه")?.forms.full, "فِي كِتَابِهِ")
    }

    func testComponentLocksAndCarrier() throws {
        let cases = try XCTUnwrap(ArabicMarks.merge("كتابه", "كِتَابَهُ", carrier: 3))
        XCTAssertEqual(cases.endings, "كتابَه")
        XCTAssertEqual(cases.internalOnly, "كِتَابهُ")
        let shadda = try XCTUnwrap(ArabicMarks.merge("علّم", "عَلَّمَ", carrier: 2))
        XCTAssertTrue(shadda.full.utf8.elementsEqual("عَلَّمَ".utf8))
        XCTAssertNil(ArabicMarks.merge("كُتِبَ", "كَتَبَ", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("أحمد", "احمد", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("قلم", "قَلَمُُ", carrier: nil))
        XCTAssertNil(ArabicMarks.merge("لمْ", "لَمّ", carrier: nil))
    }

    func testRepeatedSpellingIsNotAnIdentity() throws {
        let engine = try engine()
        let text = "📖  جاء الطالب ثم رأيت الطالب"
        let first = try XCTUnwrap(engine.analyze(text))
        let matches = first.words.filter { $0.source == "الطالب" }
        XCTAssertEqual(matches.count, 2)
        guard matches.count == 2 else { return }
        XCTAssertNotEqual(matches[0].id, matches[1].id)
        XCTAssertTrue(matches[0].full.hasSuffix("بُ"))
        XCTAssertTrue(matches[1].full.hasSuffix("بَ"))
        let second = try XCTUnwrap(engine.analyze(text, choices: [matches[1].id: "الطالب"]))
        XCTAssertEqual(second.words.first(where: { $0.id == matches[0].id })?.full, matches[0].full)
        XCTAssertTrue(second.forms.full.hasSuffix("الطالب"))
        XCTAssertEqual(second.forms.raw, text)
    }

    func testMixedInputAndWindowEdges() throws {
        let engine = try engine()
        for n in [4095, 4096, 4097, 9123] {
            let text = String(repeating: "سلم ", count: n / 4) + String(repeating: " ", count: n % 4)
            let analysis = try XCTUnwrap(engine.analyze(text))
            XCTAssertEqual(analysis.words.count, n / 4)
            XCTAssertEqual(Set(analysis.words.map(\.id)).count, n / 4)
            XCTAssertTrue(analysis.partial)
            for mode in VowelMode.allCases {
                let clean = analysis.forms.text(for: mode).unicodeScalars.filter { !EngineGlyph.isMark($0) }
                XCTAssertTrue(clean.elementsEqual(text.unicodeScalars))
            }
        }
        let mixed = "a\u{301}،\t\u{2067}👨‍👩‍👧  كُتِبَ الدرس\u{2069}\r\n123"
        let result = try XCTUnwrap(engine.analyze(mixed))
        XCTAssertTrue(result.forms.full.utf8.starts(with: "a\u{301}،\t\u{2067}👨‍👩‍👧  كُتِبَ ".utf8))
        XCTAssertTrue(result.forms.full.hasSuffix("\u{2069}\r\n123"))
        XCTAssertTrue(result.words.last?.full.hasSuffix("سُ") == true)
        XCTAssertTrue(result.forms.full.utf8.elementsEqual(try XCTUnwrap(engine.analyze(result.forms.full)).forms.full.utf8))
    }

    func testPendingConstructPreservesBothOptions() throws {
        let engine = try engine()
        let pending = try XCTUnwrap(engine.keyboardForms(for: "في كتاب"))
        XCTAssertTrue(pending.full.hasSuffix("بِ"))
        XCTAssertTrue(pending.alternatives.contains(where: { $0.hasSuffix("بٍ") }))
        let next = try XCTUnwrap(engine.keyboardForms(for: pending.full + " الطالب"))
        XCTAssertTrue(next.full.hasSuffix("بِ"))
        let typed = try XCTUnwrap(engine.keyboardForms(for: "في كتابٍ"))
        XCTAssertTrue(typed.full.hasSuffix("بٍ"))
    }

    func testInternalModeOnIsolatedAndIndeclinableWords() throws {
        let engine = try engine()
        let word = try XCTUnwrap(engine.keyboardForms(for: "كتب"))
        XCTAssertEqual(word.full, "كَتَبَ")
        XCTAssertEqual(word.internalOnly, "كَتَب")
        XCTAssertEqual(word.endings, "كتبَ")
        XCTAssertEqual(try XCTUnwrap(engine.keyboardForms(for: "كتبُ")).internalOnly.last, "بُ")
        XCTAssertTrue(try XCTUnwrap(engine.analyze("كَتَبَ الطالب")).forms.internalOnly.hasPrefix("كَتَبَ "))
        XCTAssertEqual(try XCTUnwrap(engine.keyboardForms(for: "في كتابه")).internalOnly, "فِي كِتَابهِ")
    }

    func testOccurrenceRangesSurviveCliticsAndEmoji() throws {
        let source = "🌙  وَبِكِتابه ثم كتابه"
        let result = try XCTUnwrap(try engine().analyze(source))
        let first = try XCTUnwrap(result.words.first)
        XCTAssertEqual(first.range.location, 4)
        XCTAssertTrue((source as NSString).substring(with: first.range).utf8.elementsEqual(first.source.utf8))
        XCTAssertEqual(first.decision.cuts, [1, 2, 6])
        XCTAssertTrue(first.parts.joined().utf8.elementsEqual(first.full.utf8))
        let last = try XCTUnwrap(result.words.last)
        XCTAssertEqual(last.decision.cuts, [4])
        XCTAssertNotEqual(first.id, last.id)
    }

    func testOnlyNativeKitabGlyphsAreDecodable() throws {
        var files = [try XCTUnwrap(EngineTests.fontURL)]
        if let enhanced = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            files.append(enhanced)
        }
        for file in files {
            let provider = try XCTUnwrap(CGDataProvider(url: file as CFURL))
            let font = CTFontCreateWithGraphicsFont(try XCTUnwrap(CGFont(provider)), 24, nil, nil)
            let count = CTFontGetGlyphCount(font)
            XCTAssertGreaterThan(count, TashkeelEngine.nativeGlyphCount)
            var recognized = 0
            for id in 1..<count {
                guard let name = CTFontCopyNameForGlyph(font, CGGlyph(id)) as String?,
                      EngineGlyph(name: name) != nil else { continue }
                XCTAssertLessThan(id, TashkeelEngine.nativeGlyphCount, name)
                recognized += 1
            }
            XCTAssertEqual(recognized, 190)
        }
    }

    func testOptionalEditorFaceUsesItsOwnPin() throws {
        XCTAssertNil(TashkeelEngine.contextual(url: EngineTests.fontURL))
        let url = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf")
        if let url {
            let candidate = try XCTUnwrap(TashkeelEngine.contextual(url: url))
            XCTAssertNil(TashkeelEngine(fontURL: url))
            let forms = try XCTUnwrap(candidate.forms(for: "جاء الطالب"))
            XCTAssertTrue(forms.full.hasSuffix("بُ"))
            XCTAssertTrue(try XCTUnwrap(candidate.forms(for: "قرأت كتابه")).full.hasSuffix("بَهُ"))
        } else {
            XCTAssertNotNil(try engine().forms(for: "جاء الطالب"))
        }
    }

    func testOrderedPolicyKeysDistinguishCandidatePositions() throws {
        // Swift considers these adjacent combining marks canonically equal.
        // The policy uses them as three ordered, independent candidate labels.
        XCTAssertEqual("ََْ", "ََْ")
        let policy = try XCTUnwrap(ReadingPolicy.bundled)
        XCTAssertEqual(policy.rules.count, 419)
        var d = try XCTUnwrap(ArabicGrammar.analyze(["قد"], baseline: ["قَدَ"]).first)
        XCTAssertEqual(d.reading, "قَدْ")
        XCTAssertEqual(policy.select(d, original: "قد", prior: "قَدَ", ranked: "قَدَ",
                                     allLabeled: false), "قَدْ")
        d.reading = "قَدَ"
        XCTAssertEqual(policy.select(d, original: "قد", prior: "قَدَ", ranked: "قَدْ",
                                     allLabeled: false), "قَدْ")
    }

    func testUncertainAttachmentDoesNotOverrideTypedOrCertainEvidence() throws {
        let policy = try XCTUnwrap(ReadingPolicy.bundled)
        let words = ["كتاب", "الطالب", "الجَديد"]
        let ranked = ["كِتَابٍ", "الطَّالِبَ", "الجَدِيدُ"]
        let parsed = ArabicGrammar.analyze(words, baseline: ranked)
        XCTAssertTrue(parsed.allSatisfy(\.hasResolvedRole))
        XCTAssertTrue(parsed[2].uncertain)
        let selected = words.indices.map {
            policy.select(parsed[$0], original: words[$0], prior: ranked[$0],
                          ranked: ranked[$0], allLabeled: true)
        }
        XCTAssertEqual(selected, ["كِتَابُ", "الطَّالِبِ", "الجَدِيدُ"])
        XCTAssertTrue(parsed[2].reading.hasSuffix("دِ"))
        XCTAssertEqual(policy.select(parsed[2], original: "الجَديدِ", prior: ranked[2],
                                     ranked: ranked[2], allLabeled: true), parsed[2].reading)
    }

    func testSupportedGenitivesSurviveAnUnknownNeighbor() throws {
        let policy = try XCTUnwrap(ReadingPolicy.bundled)
        for head in ["في", "باب"] {
            let words = [head, "البيت", "زغلطم"]
            let ranked = [head, "الْبَيْتَ", "زغلطم"]
            let parsed = ArabicGrammar.analyze(words, baseline: ranked)
            XCTAssertFalse(parsed[2].hasResolvedRole)
            XCTAssertEqual(parsed[1].state, "مجرور")
            XCTAssertEqual(policy.select(parsed[1], original: words[1], prior: "الْبَيْتِ",
                                         ranked: ranked[1], allLabeled: false), "الْبَيْتِ")
        }
    }

    func testEditorKeepsSourceLocksAndOverrides() throws {
        let url = Bundle(for: Self.self).url(forResource: "ArabicScorer", withExtension: "bin")
        let model = try XCTUnwrap(ArabicScorer(url: url))
        let engine = try engine()
        for fragment in ["العمل", "العَمل", "الكتاب"] {
            let single = try XCTUnwrap(engine.analyze(fragment, scorer: model))
            let word = try XCTUnwrap(single.words.first)
            XCTAssertTrue(word.decision.uncertain)
            XCTAssertEqual(word.full, word.decision.reading)
            XCTAssertTrue(word.full.unicodeScalars.last == "ُ")
        }
        let text = "كتاب الطالب الجَديدِ، في كِتابه"
        let result = try XCTUnwrap(engine.analyze(text, scorer: model))
        XCTAssertTrue(result.modelAvailable)
        XCTAssertTrue(result.words[2].full.hasSuffix("دِ"))
        XCTAssertTrue(result.words[2].full.contains("جَ"))
        XCTAssertTrue(result.forms.endings.hasSuffix("في كِتابِه"))
        let id = result.words[2].id
        let literal = try XCTUnwrap(engine.analyze(text, choices: [id: "الجَديدِ"], scorer: model))
        XCTAssertTrue(literal.words[2].full.utf8.elementsEqual("الجَديدِ".utf8))
        XCTAssertEqual(literal.words.last?.full, result.words.last?.full)
    }

    func testBadChoicesCannotChangeSource() throws {
        let engine = try engine()
        for wrong in ["بديل", "كتاب  ", "كتاب\u{200f}", "كِتَابُُ"] {
            let output = try XCTUnwrap(engine.analyze("كتاب", choices: [0: wrong]))
            XCTAssertEqual(output.forms.full, "كتاب")
            XCTAssertTrue(output.words.first?.conflict == true)
        }
    }

    /// Exercise the loader called by WritingView. A direct engine measurement
    /// alone can pass even when the screen never initializes a provider.
    func testWritingScreenUsesItsPinnedProvidersBeforeAndAfterRelease() async throws {
        let bundle = Bundle.main
        let engine: TashkeelEngine
        if let face = bundle.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            engine = try XCTUnwrap(TashkeelEngine.contextual(url: face))
        } else {
            engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        }
        let tables = try XCTUnwrap(ArabicScorer(url: bundle.url(forResource: "ArabicScorer", withExtension: "bin")))
        let pinned = try XCTUnwrap(ArabicProviders())
        let reader = PassageVocalizer()
        let examples = ["استمع الطلاب إلى شرح الأستاذ في القاعة", "كتب الطبيب رسالة إلى زميله",
                        "جاء الطالب، رأيت الطالب", "لم يكتب الطالب", "اجتهد فتنجح", "قرأتُ القصة قراءة"]
        for _ in 0..<2 {
            for text in examples {
                let expected = try XCTUnwrap(engine.analyze(text, scorer: tables, sentence: pinned.sentence,
                                                          selection: pinned.selection, syntax: pinned.syntax))
                guard case let .forms(result) = await reader.review(text, choices: [:]) else {
                    XCTFail("No application preview for \(text)")
                    return
                }
                XCTAssertEqual(result.forms.raw, text)
                XCTAssertTrue(result.modelAvailable)
                for mode in VowelMode.allCases {
                    XCTAssertTrue(result.forms.text(for: mode).utf8.elementsEqual(expected.forms.text(for: mode).utf8),
                                  "Incorrect bundled reader for \(text) in \(mode)")
                }
                XCTAssertEqual(result.words.map(\.decision.role), expected.words.map(\.decision.role), text)
                XCTAssertEqual(result.words.map(\.governor), expected.words.map(\.governor), text)
                XCTAssertEqual(result.words.map(\.decision.sign), expected.words.map(\.decision.sign), text)
                XCTAssertEqual(result.words.map(\.decision.carrier), expected.words.map(\.decision.carrier), text)
                XCTAssertEqual(result.words.map(\.decision.uncertain), expected.words.map(\.decision.uncertain), text)
            }
            await reader.releaseFont()
        }
    }

    func testWritingScreenRejectsAnUnverifiedModelFamilyButKeepsTheOriginal() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let info = ["CFBundleIdentifier": "org.example.kitab.\(UUID().uuidString)", "CFBundlePackageType": "BNDL"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: folder.appendingPathComponent("Info.plist"))
        try fm.copyItem(at: XCTUnwrap(EngineTests.fontURL), to: folder.appendingPathComponent("TashkeelKitab.ttf"))
        let scorer = try XCTUnwrap(Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin"))
        try fm.copyItem(at: scorer, to: folder.appendingPathComponent("ArabicScorer.bin"))
        try Data("broken".utf8).write(to: folder.appendingPathComponent("ArabicSentence.bin"))
        let bundle = try XCTUnwrap(Bundle(url: folder))
        XCTAssertNil(ArabicProviders(bundle: bundle))
        let reader = ArabicWriter(bundle: bundle)
        let text = "جاء الطالبُ، ولقيتُ الطالبَ"
        guard case let .forms(analysis) = reader.review(text, choices: [:]) else {
            return XCTFail("No safe fallback for missing or damaged optional resources")
        }
        XCTAssertFalse(analysis.modelAvailable)
        XCTAssertTrue(analysis.forms.raw.utf8.elementsEqual(text.utf8))
        XCTAssertEqual(analysis.words[1].finalCluster, "بُ")
        XCTAssertEqual(analysis.words[3].finalCluster, "بَ")
    }

    func testWritingScreenKeepsTheConnectingVowelWithASentenceModel() async throws {
        let reader = PassageVocalizer()
        for (input, index, expected) in [
            ("عاد المسافر من الرحلة في الصباح", 2, "مِنَ"),
            ("أخذ الطفل الكتاب من الرف", 3, "مِنَ"),
            ("مَنِ الطالب؟", 0, "مَنِ"),
            ("عاد المسافر مِنْ الرحلة", 2, "مِنْ"),
            ("جاء من بيت صديقه", 1, "مِنْ")
        ] {
            guard case let .forms(analysis) = await reader.review(input, choices: [:]) else {
                XCTFail("Missing editor analysis")
                return
            }
            let word = analysis.words[index]
            XCTAssertEqual(word.full, expected, input)
            XCTAssertTrue(analysis.forms.raw.utf8.elementsEqual(input.utf8))
            XCTAssertFalse(word.conflict, input)
        }
    }

    func testOriginalSukunIsAnOptionalRealizationNotAChangeOfCase() async throws {
        let reader = PassageVocalizer()
        for (text, offset, connected, underlying) in [
            ("عاد المسافر من الرحلة", 2, "مِنَ", "مِنْ"),
            ("من المدرسةِ", 0, "مِنَ", "مِنْ"),
            ("مَن الطالبُ؟", 0, "مَنِ", "مَنْ"),
            ("لم يكتب الطالب", 1, "يَكْتُبِ", "يَكْتُبْ"),
            ("فليكتب الطالب الدرس", 0, "فَلْيَكْتُبِ", "فَلْيَكْتُبْ"),
            ("اقرأ الكتاب فتفهم", 0, "اِقْرَأِ", "اِقْرَأْ"),
            ("جاءت الطالبة", 0, "جَاءَتِ", "جَاءَتْ"),
            ("اجتهدت الطالبة اجتهادا", 0, "اِجْتَهَدَتِ", "اِجْتَهَدَتْ")
        ] {
            guard case let .forms(a) = await reader.review(text, choices: [:]),
                  case let .forms(b) = await reader.review(text, choices: [:], underlyingSukun: true)
            else { XCTFail(text); return }
            XCTAssertEqual(a.words[offset].full, connected, text)
            XCTAssertEqual(b.words[offset].full, underlying, text)
            XCTAssertTrue(a.hasLinkingVowels && b.hasLinkingVowels, text)
            XCTAssertEqual(a.words.map(\.governor), b.words.map(\.governor), text)
            XCTAssertEqual(a.words.map(\.decision.role), b.words.map(\.decision.role), text)
            XCTAssertEqual(a.words.map(\.decision.sign), b.words.map(\.decision.sign), text)
            XCTAssertEqual(a.words.map(\.decision.state), b.words.map(\.decision.state), text)
            XCTAssertEqual(a.words.map(\.id), b.words.map(\.id), text)
            for i in a.words.indices where i != offset {
                XCTAssertEqual(a.words[i].full, b.words[i].full, text)
            }
            XCTAssertTrue(b.forms.raw.utf8.elementsEqual(text.utf8), text)
            XCTAssertFalse(b.words[offset].conflict, text)
        }
    }

    func testRenderingUnderlyingSukunCannotRewriteAWeakStemAnAcceptedFormOrAQuotation() async throws {
        let reader = PassageVocalizer()
        let source = try XCTUnwrap(ArabicWitness.shared.verse(chapter: 2, number: 25))
        for text in ["مِنَ المدرسة", "منْ البيت", "قَرَأْتِ الدرس", "جَاءَتِ الطالبة", "اتق الله تفلح",
                     "لم يرم الكرة", "من. الدار", "قرأت كتاب الطالب", "في البيت", source.text] {
            guard case let .forms(a) = await reader.review(text, choices: [:]),
                  case let .forms(b) = await reader.review(text, choices: [:], underlyingSukun: true)
            else { XCTFail("Missing pair"); return }
            XCTAssertFalse(a.hasLinkingVowels, text)
            XCTAssertTrue(b.forms.full.utf8.elementsEqual(a.forms.full.utf8), text)
            XCTAssertTrue(b.forms.raw.utf8.elementsEqual(text.utf8), text)
            if text == source.text { XCTAssertTrue(b.forms.full.utf8.elementsEqual(source.text.utf8)) }
        }
        let input = "من المدرسةِ"
        guard case let .forms(chosen) = await reader.review(input, choices: [0: "مِنَ"], underlyingSukun: true) else {
            return XCTFail("No review")
        }
        XCTAssertEqual(chosen.words[0].full, "مِنَ")
        XCTAssertFalse(chosen.hasLinkingVowels)
    }

}
