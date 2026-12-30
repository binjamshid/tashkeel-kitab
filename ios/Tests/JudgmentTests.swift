import Foundation
import XCTest

/// Construct contrasts independently of the parser's lexicon. A correct
/// printed vowel is insufficient if the governor, role or carrier is wrong.
/// These are synthetic regressions, not independent accuracy observations.
final class JudgmentTests: XCTestCase {
    private static let engine: TashkeelEngine? = {
        if let face = Bundle.main.url(forResource: "KitabBayan-Regular", withExtension: "ttf") {
            return TashkeelEngine.contextual(url: face)
        }
        return TashkeelEngine(fontURL: EngineTests.fontURL)
    }()
    private static let providers = ArabicProviders()
    private static let scorer = ArabicScorer(url: Bundle.main.url(forResource: "ArabicScorer", withExtension: "bin"))

    private func analyze(_ input: String) throws -> ArabicAnalysis {
        let engine = try XCTUnwrap(Self.engine)
        let model = try XCTUnwrap(Self.scorer)
        let providers = try XCTUnwrap(Self.providers)
        let result = try XCTUnwrap(engine.analyze(input, scorer: model, sentence: providers.sentence,
                                                  selection: providers.selection, syntax: providers.syntax))
        XCTAssertTrue(input.utf8.elementsEqual(result.forms.raw.utf8))
        XCTAssertEqual(result.words.count, input.split(separator: " ").count)
        for word in result.words {
            XCTAssertEqual(word.source, (input as NSString).substring(with: word.range))
            XCTAssertTrue(word.full.unicodeScalars.filter { !EngineGlyph.isMark($0) }.elementsEqual(
                word.source.unicodeScalars.filter { !EngineGlyph.isMark($0) }))
            XCTAssertFalse(word.decision.reason.isEmpty)
            XCTAssertFalse(word.decision.reasonEN.isEmpty)
        }
        return result
    }

    private func check(_ result: ArabicAnalysis, _ index: Int, _ role: String, _ state: String,
                       _ mark: Unicode.Scalar, _ head: Int, tail: Int = 0,
                       file: StaticString = #filePath, line: UInt = #line) {
        let word = result.words[index]
        let hint = "\(result.forms.raw) · \(word.full) · \(word.decision.role) · \(word.decision.state)"
        let carrier = word.source.count - tail - 1
        XCTAssertEqual(word.decision.role, role, hint, file: file, line: line)
        XCTAssertEqual(word.decision.state, state, hint, file: file, line: line)
        XCTAssertEqual(word.governor, result.words[head].id, hint, file: file, line: line)
        XCTAssertEqual(word.decision.carrier, carrier, hint, file: file, line: line)
        XCTAssertTrue(Array(word.full)[carrier].unicodeScalars.contains(mark), hint, file: file, line: line)
        XCTAssertTrue(Array(result.forms.endings.split(separator: " ")[index])[carrier].unicodeScalars.contains(mark),
                      hint, file: file, line: line)
    }

    func testVoiceAndReversibleOrder() throws {
        let frames = [
            ("كَتَبَ", "كُتِبَ", ["التقرير", "الخطاب", "المقال", "النص"]),
            ("نَشَرَ", "نُشِرَ", ["الإعلان", "البيان", "البحث", "الخبر"]),
            ("فَتَحَ", "فُتِحَ", ["الباب", "الظرف", "الممر", "الصندوق"]),
            ("حَمَلَ", "حُمِلَ", ["الكتاب", "المتاع", "المصباح", "الطرد"]),
            ("جَمَعَ", "جُمِعَ", ["المال", "الورق", "الحطب", "القمح"]),
            ("رَفَعَ", "رُفِعَ", ["الصوت", "الستار", "الحاجز", "القلم"])
        ]
        var cases = 0
        for (active, passive, objects) in frames {
            for object in objects {
                check(try analyze(passive + " " + object), 1, "نائب فاعل", "مرفوع", "ُ", 0)
                cases += 1
                for subject in ["الطالب", "الرجل", "العامل", "المراقب", "المشرف"] {
                    let ordinary = try analyze([active, subject, object].joined(separator: " "))
                    check(ordinary, 1, "فاعل", "مرفوع", "ُ", 0)
                    check(ordinary, 2, "مفعول به", "منصوب", "َ", 0)
                    let reversed = try analyze([active, object + "َ", subject].joined(separator: " "))
                    check(reversed, 1, "مفعول به", "منصوب", "َ", 0)
                    check(reversed, 2, "فاعل", "مرفوع", "ُ", 0)
                    cases += 2
                }
            }
        }
        XCTAssertEqual(cases, 264)
    }

    func testGrammaticalAndWrittenEndings() throws {
        var cases = 0
        for stem in ["كتاب", "قلم", "بيت", "مدرسة", "سيارة", "مدينة", "حديقة"] {
            let host = stem.hasSuffix("ة") ? String(stem.dropLast()) + "ت" : stem
            for pronoun in ["ه", "ها", "هم", "هما"] {
                let word = host + pronoun
                for prep in ["في", "على", "من", "إلى"] {
                    let analysis = try analyze(prep + " " + word)
                    check(analysis, 1, "اسم مجرور", "مجرور", "ِ", 0, tail: pronoun.count)
                    if pronoun == "ه" { XCTAssertTrue(analysis.words[1].full.hasSuffix("هِ")) }
                    cases += 1
                }
                let object = try analyze("رأيت " + word)
                check(object, 1, "مفعول به", "منصوب", "َ", 0, tail: pronoun.count)
                if pronoun == "ه" { XCTAssertTrue(object.words[1].full.hasSuffix("هُ")) }
                cases += 1
            }
        }
        XCTAssertEqual(cases, 140)
    }

    func testCaseNotDeterminedBySurfaceVowel() throws {
        for plural in ["المعلمات", "الطبيبات", "المهندسات", "الباحثات"] {
            check(try analyze("رأيت " + plural), 1, "مفعول به", "منصوب", "ِ", 0)
            check(try analyze("على " + plural), 1, "اسم مجرور", "مجرور", "ِ", 0)
        }
        for plural in ["مدارس", "مساجد", "مصابيح", "حدائق", "منازل", "متاحف"] {
            check(try analyze("في " + plural), 1, "اسم مجرور", "مجرور", "َ", 0)
            check(try analyze("في ال" + plural), 1, "اسم مجرور", "مجرور", "ِ", 0)
            check(try analyze("في " + plural + " المدينة"), 1, "اسم مجرور", "مجرور", "ِ", 0)
        }
    }

    func testStructuralEndingsOutrankAnUnknownNeighbour() throws {
        let cases = [
            ("عُلِمَ الخبر أمس", 1, "رُ", "نائب فاعل"),
            ("شُرِحَ المفهوم فجأة", 1, "مُ", "نائب فاعل"),
            ("جاء المسافرون إلا رجلا", 1, "ونَ", "فاعل"),
            ("إنما المؤمنون إخوة", 1, "ونَ", "مبتدأ"),
            ("كأن المسافرين متعبون", 1, "ينَ", "اسم كأن"),
            ("كأن المسافرين متعبون", 2, "ونَ", "خبر كأن"),
            ("في مساجد كثيرة", 1, "دَ", "اسم مجرور"),
            ("قرأت شعر المتنبي", 2, "يِّ", "مضاف إليه")
        ]
        for (text, index, ending, role) in cases {
            let word = try analyze(text).words[index]
            XCTAssertTrue(word.full.hasSuffix(ending), "\(text) · \(word.full)")
            XCTAssertEqual(word.decision.role, role, text)
        }
        for word in ["القانون", "الزيتون", "الليمون", "المليون", "الحصان", "البرهان"] {
            let d = try analyze("في " + word).words[1]
            XCTAssertNotEqual(d.decision.sign, "الياء", word)
            XCTAssertTrue(d.full.hasSuffix("نِ"), word)
        }
    }

    func testKeyboardMaintainsSubjectSuffixAndObjectCase() throws {
        let engine = try XCTUnwrap(TashkeelEngine(fontURL: EngineTests.fontURL))
        let scorer = try XCTUnwrap(Self.scorer)
        let keys = ArabicProviders.keyboard()
        XCTAssertEqual(keys != nil, ArabicProviders.keyboardPin != nil)
        for (text, final) in [("رأيت العامل", "لَ"), ("رأيت الطالبات", "تِ"), ("قرأت كتابه", "بَهُ"),
                              ("لن يكتب", "بَ"), ("لم يكتب", "بْ"), ("كُتِبَ الدرس", "سُ")] {
            var accepted = [String]()
            for raw in text.split(separator: " ") {
                let input = (Array(accepted.suffix(2)) + [String(raw)]).joined(separator: " ")
                let forms = try XCTUnwrap(engine.keyboardForms(for: input, scorer: scorer, predictor: keys))
                accepted.append(try XCTUnwrap(forms.full.split(separator: " ").last.map(String.init)))
            }
            XCTAssertTrue(try XCTUnwrap(accepted.last).hasSuffix(final), accepted.joined(separator: " "))
            if text.hasPrefix("قرأت") || text.hasPrefix("رأيت") {
                XCTAssertTrue(accepted[0].hasSuffix("تُ"), accepted[0])
            }
        }
    }

    func testFeminineAndSpeakerTaa() throws {
        for (verb, subject, object) in [("كتبت", "الطالبة", "الدرس"), ("حملت", "الممرضة", "الطفل"),
                                        ("فتحت", "المعلمة", "الصندوق"), ("جمعت", "الباحثة", "البيانات")] {
            let s = try analyze([verb, subject, object].joined(separator: " "))
            XCTAssertTrue(s.words[0].full.hasSuffix("تِ"), s.forms.full)
            XCTAssertEqual(s.words[1].decision.role, "فاعل", s.forms.full)
            XCTAssertEqual(s.words[2].decision.role, "مفعول به", s.forms.full)
            XCTAssertTrue(s.words[1].full.hasSuffix("ةُ"), s.forms.full)
        }
        let speaker = try analyze("كَتَبْتُ الرسالة")
        XCTAssertTrue(speaker.words[0].full.utf8.elementsEqual("كَتَبْتُ".utf8))
        XCTAssertEqual(speaker.words[1].decision.role, "مفعول به")
        let explicit = try analyze("كَتَبَتْ التلميذة الدرس")
        XCTAssertTrue(explicit.words[0].full.utf8.elementsEqual("كَتَبَتْ".utf8))
        XCTAssertEqual(explicit.words[1].decision.role, "فاعل")
    }

    func testMoodAndCommandAreNotPassive() throws {
        for verb in ["أَكْرِمْ", "أَغْلِقْ", "أَرْسِلْ"] {
            let s = try analyze(verb + " الكتاب")
            XCTAssertEqual(s.words[0].decision.pos, "فعل أمر")
            XCTAssertEqual(s.words[1].decision.role, "مفعول به")
            XCTAssertTrue(s.words[1].full.hasSuffix("بَ"))
            XCTAssertTrue(s.words[0].full.utf8.elementsEqual(verb.utf8))
        }
        let order = try analyze("لا تهمل واجبك")
        XCTAssertEqual(order.words[0].decision.role, "لا الناهية")
        XCTAssertEqual(order.words[1].decision.state, "مجزوم")
        XCTAssertEqual(order.words[1].full, "تُهْمِلْ")
        XCTAssertTrue(order.words[1].decision.uncertain)
        XCTAssertTrue(order.words[1].alternatives.contains("تُهْمِلُ"))
        XCTAssertEqual(order.words[2].full, "وَاجِبَكَ")
        let negative = try analyze("لا تُهْمِلُ المدرسة طلابها")
        XCTAssertEqual(negative.words[0].decision.role, "حرف نفي")
        XCTAssertEqual(negative.words[1].decision.state, "مرفوع")
        XCTAssertEqual(negative.words[2].decision.role, "فاعل")
        let explained = try analyze("ازداد الباحث علما")
        XCTAssertEqual(explained.words[2].full, "عِلْمًا")
        XCTAssertEqual(explained.words[2].decision.role, "تمييز")
    }
}
