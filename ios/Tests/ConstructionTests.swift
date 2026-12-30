import Foundation
import XCTest

final class ConstructionTests: XCTestCase {
    private static let provider: TashkeelEngine? = {
        if let face = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            return TashkeelEngine.contextual(url: face)
        }
        return TashkeelEngine(fontURL: EngineTests.fontURL)
    }()
    private static let enhanced = ArabicProviders()
    private static let scorer = ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin"))

    private func analysis(_ input: String, choices: [Int:String] = [:]) throws -> ArabicAnalysis {
        let engine = try XCTUnwrap(Self.provider)
        let model = try XCTUnwrap(Self.scorer)
        let providers = try XCTUnwrap(Self.enhanced)
        return try XCTUnwrap(engine.analyze(input, choices: choices, scorer: model, sentence: providers.sentence,
                                            selection: providers.selection, syntax: providers.syntax))
    }

    func testMeaningsAndCaseAreIndependent() throws {
        for (source, meaning, english) in [
            ("رفع الحارس العلم", "الراية", "a flag"),
            ("نشر المعلم العلم", "المعرفة أو التخصص", "knowledge or a discipline"),
            ("تمشيط الشعر", "شعر الجسم", "hair"),
            ("إلقاء الشعر", "الكلام الموزون", "poetry")
        ] {
            let word = try XCTUnwrap(analysis(source).words.last)
            let gloss = try XCTUnwrap(ArabicSenses.gloss(word.full, decision: word.decision), source)
            XCTAssertEqual(gloss.ar, meaning)
            XCTAssertEqual(gloss.en, english)
        }
        let only = try XCTUnwrap(analysis("علم").words.first)
        XCTAssertNil(ArabicSenses.gloss("علم", decision: only.decision))
        XCTAssertTrue(only.decision.uncertain)
        let bound = try XCTUnwrap(analysis("قرأت كتابه").words.last)
        XCTAssertEqual(bound.carrierCluster, "بَ")
        XCTAssertEqual(bound.finalCluster, "هُ")
    }

    func testPauseIsGuidanceAndNeverRewritesConnectedText() throws {
        let cases: [(String, Int, ArabicPause)] = [
            ("لم يكتب الطالب", 1, .connected), ("في المدرسة", 1, .taMarbuta),
            ("رأيت كتابًا", 1, .longA), ("على الطالب", 1, .still), ("في الصَّفِّ", 1, .doubled)
        ]
        for (text, i, expected) in cases {
            let result = try analysis(text)
            let preview = result.forms.full
            let word = result.words[i]
            XCTAssertEqual(ArabicPause.guidance(word.full, decision: word.decision), expected, text)
            XCTAssertTrue(result.forms.raw.utf8.elementsEqual(text.utf8))
            XCTAssertEqual(preview, result.forms.full)
        }
        for verb in ["يكتب", "يفهم", "ينشر", "يحفظ", "يجمع"] {
            for following in ["الطالب", "الذي حضر", "اسم الطالب"] {
                let result = try analysis("لم " + verb + " " + following)
                let predicate = result.words[1]
                XCTAssertEqual(predicate.decision.state, "مجزوم", result.forms.full)
                XCTAssertEqual(predicate.governor, 0)
                XCTAssertEqual(ArabicPause.guidance(predicate.full, decision: predicate.decision), .connected,
                               result.forms.full)
                XCTAssertFalse(predicate.conflict, result.forms.full)
                XCTAssertTrue(predicate.full.hasSuffix(String(verb.last!)+"ِ"), result.forms.full)
                XCTAssertTrue(predicate.alternatives.allSatisfy { $0.hasSuffix(String(verb.last!)+"ِ") })
            }
            let locked = try analysis("لم " + verb + "ْ الطالب").words[1]
            XCTAssertTrue(locked.full.hasSuffix(String(verb.last!)+"ْ"))
            let separate = try analysis("لم " + verb + "، الطالب").words[1]
            XCTAssertTrue(separate.full.hasSuffix(String(verb.last!)+"ْ"))
        }
        let stopped = try analysis("لم يكتبْ")
        XCTAssertNil(ArabicPause.guidance(stopped.words[1].full, decision: stopped.words[1].decision))
        XCTAssertEqual(stopped.words[1].decision.state, "مجزوم")
        XCTAssertTrue(stopped.forms.full.hasSuffix("بْ"))
    }

    func testIllustrationsNeverClaimOrRewriteTheUserSource() throws {
        for (text, target, examples) in [
            ("ما أحسن الصيف!", 1, ["mubarrad.exclamation"]),
            ("فُتِحَ الممر", 1, ["4:28"]),
            ("رأيت المعلمات", 1, ["2:25"]),
            ("في مساجد", 1, ["4:86", "95:4"]),
            ("رأيت طالبَيْنِ", 1, ["55:19"]),
            ("لم يكتب", 1, ["112:3"]),
            ("لم يكن المسافر متعبا", 1, ["98:1"]),
            ("أحسن بالصديق!", 0, ["19:38"]),
            ("نعم الرجل زيد", 0, ["38:30"]),
            ("بئس الخلق الكذب", 0, ["18:29"]),
            ("كم كتاب قرأت!", 0, ["2:249"]),
            ("على المدير نفسه", 2, ["15:30"]),
            ("يا أيها الرجل", 2, ["2:21"]),
            ("من يزرع يحصد", 0, ["99:7"]),
            ("جاء الطلاب إلا زيدا", 3, ["7:11"])
        ] {
            let report = try analysis(text)
            XCTAssertTrue(report.forms.raw.utf8.elementsEqual(text.utf8))
            let word = report.words[target]
            XCTAssertFalse(word.protected)
            XCTAssertEqual(word.illustrations.map(\.id), examples, text)
            for source in word.illustrations {
                XCTAssertNotNil(source.locus)
                XCTAssertNotNil(source.note)
            }
        }
        XCTAssertTrue(try analysis("علم").words[0].illustrations.isEmpty)
    }

    func testSameLettersDifferentSyntax() throws {
        for (form, noun) in [("أجمل", "السماء"), ("أحسن", "الصيف"), ("أعظم", "الأمانة"),
                             ("أسرع", "القطار"), ("أكرم", "الضيف")] {
            let stem = "ما " + form + " " + noun
            let exclamation = try analysis(stem + "!")
            let question = try analysis(stem + "؟")
            XCTAssertEqual(exclamation.words[2].decision.role, "مفعول به", stem)
            XCTAssertTrue(exclamation.words[1].full.hasSuffix(String(form.last!)+"َ"))
            XCTAssertTrue(exclamation.forms.full.hasSuffix(String(noun.last!)+"َ!"))
            XCTAssertEqual(question.words[2].decision.role, "مضاف إليه", stem)
            XCTAssertTrue(question.words[1].full.hasSuffix(String(form.last!)+"ُ"))
            XCTAssertTrue(question.forms.full.hasSuffix(String(noun.last!)+"ِ؟"))
            for a in [question, exclamation] {
                XCTAssertEqual(a.words[2].governor, a.words[1].id)
                XCTAssertFalse(a.words.contains(where: { $0.conflict }))
            }
            let unknown = try analysis(stem)
            XCTAssertTrue(unknown.words.allSatisfy { $0.decision.uncertain })
            let word = unknown.words[2]
            let alternatives = Set(word.alternatives + [word.full])
            XCTAssertTrue(alternatives.contains(exclamation.words[2].full))
            XCTAssertTrue(alternatives.contains(question.words[2].full))
            let chosen = try analysis(stem, choices: [word.id:question.words[2].full])
            XCTAssertEqual(chosen.words[1].full, question.words[1].full)
            XCTAssertEqual(chosen.words[2].decision.role, "مضاف إليه")
        }
    }

    func testEvidenceBeforePunctuationAndNoCrossClauseInfluence() throws {
        let mixed = try analysis("ما أجملُ السماءِ! ما أَجْمَلَ السماءَ؟ ما أحسنَ الطالبُ.")
        XCTAssertEqual(mixed.words[2].decision.role, "مضاف إليه")
        XCTAssertEqual(mixed.words[5].decision.role, "مفعول به")
        XCTAssertEqual(mixed.words[8].decision.role, "فاعل")
        XCTAssertTrue(mixed.forms.full.contains("السَّمَاءِ!"))
        XCTAssertTrue(mixed.forms.full.contains("السَّمَاءَ؟"))
        let uncertain = try analysis("ما أجمل السماء؟!")
        XCTAssertTrue(uncertain.words[1].decision.uncertain)
        let contradictory = try analysis("ما أجملُ السماءَ!")
        XCTAssertTrue(contradictory.words[1].decision.uncertain)
        XCTAssertTrue(contradictory.words[1].full.hasSuffix("لُ"))
        XCTAssertTrue(contradictory.words[2].full.hasSuffix("ءَ"))
        for input in ["ما أكل الولد؟", "ما أكتب الآن!", "ما أجمل، السماء!", "ما أحسن المعلم إلى الفقير"] {
            XCTAssertFalse(try analysis(input).words.contains { $0.decision.role == "فعل التعجب" })
        }
    }
}
