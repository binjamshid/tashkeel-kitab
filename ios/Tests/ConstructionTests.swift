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

    func testNegationDistinguishesTwoCaseSystemsAndRestriction() throws {
        for (text, subject, predicate) in [("ما الطالب مجتهدا","الطَّالِبُ","مُجْتَهِدًا"),
                                          ("ما خالد مسافرا","خَالِدٌ","مُسَافِرًا"),
                                          ("ما المعلمة غائبةً","الْمُعَلِّمَةُ","غَائِبَةً")] {
            let result = try analysis(text)
            XCTAssertEqual(result.forms.raw, text)
            XCTAssertEqual(result.forms.full, "مَا " + subject + " " + predicate)
            XCTAssertEqual(result.words[0].decision.role, "ما الحجازية")
            XCTAssertEqual(result.words[1].decision.role, "اسم ما")
            XCTAssertEqual(result.words[2].decision.role, "خبر ما")
            XCTAssertEqual(result.words[2].decision.state, "منصوب")
            XCTAssertEqual(result.words[2].governor, 0)
            XCTAssertFalse(result.words.contains(where: \.conflict))
        }
        let ordinary = try analysis("ما زيدٌ قائمٌ")
        XCTAssertEqual(ordinary.forms.full, "مَا زَيْدٌ قَائِمٌ")
        XCTAssertEqual(ordinary.words[1].decision.role, "مبتدأ")
        XCTAssertEqual(ordinary.words[2].decision.role, "خبر")
        XCTAssertEqual(ordinary.words[2].decision.state, "مرفوع")
        let open = try analysis("ما الطالبة غائبة")
        XCTAssertTrue(open.words.last!.decision.uncertain)
        XCTAssertTrue(open.words[2].alternatives.contains("غَائِبَةٌ"))
        let reversed = try analysis(open.forms.raw, choices: [open.words[2].id:"غَائِبَةٌ"])
        XCTAssertEqual(reversed.words[1].decision.role, "مبتدأ")
        XCTAssertEqual(reversed.words[2].decision.state, "مرفوع")
        let limited = try analysis("ما الطالب إلا مجتهد")
        XCTAssertEqual(limited.forms.full, "مَا الطَّالِبُ إِلَّا مُجْتَهِدٌ")
        XCTAssertEqual(limited.words[2].decision.role, "أداة حصر")
        XCTAssertEqual(limited.words[3].decision.role, "خبر")
        XCTAssertEqual(limited.words[3].governor, limited.words[1].id)
        for text in ["ما جاء إلا زيد","ما أجمل السماء!","ما الطالب؟","ما كتب الطالب","ما عندي كتاب"] {
            XCTAssertNotEqual(try analysis(text).words[0].decision.role, "ما الحجازية", text)
        }
    }

    func testReinforcingBaSeparatesSurfaceCaseFromPosition() throws {
        let result = try analysis("ما الطالب بغائب")
        XCTAssertEqual(result.forms.full, "مَا الطَّالِبُ بِغَائِبٍ")
        XCTAssertEqual(result.forms.endings, "ما الطالبُ بغائبٍ")
        XCTAssertEqual(result.words[2].parts, ["بِ","غَائِبٍ"])
        XCTAssertEqual(result.words[2].decision.role, "خبر ما")
        XCTAssertEqual(result.words[2].decision.state, "مجرور لفظًا منصوب محلًّا")
        XCTAssertTrue(result.words[2].decision.uncertain)
        XCTAssertTrue(result.words[2].decision.reason.contains("الرفع"))
        XCTAssertTrue(result.words[2].decision.reasonEN.contains("nominative"))
        XCTAssertNotEqual(try analysis("ما الطالب بالبيت").words.last?.decision.state,
                          "مجرور لفظًا منصوب محلًّا")
        XCTAssertNotEqual(try analysis("ما الطالب بِغَائِبٌ").words.last?.decision.state,
                          "مجرور لفظًا منصوب محلًّا")
    }

    func testResumedObjectAndUnexpressedGovernor() throws {
        for (text, subject, verb) in [("الكتاب قرأتُه","الْكِتَاب","قَرَأْتُهُ"),
                                      ("الرسالة كتبتُها","الرِّسَالَة","كَتَبْتُهَا"),
                                      ("الطالب أكرمتُه","الطَّالِب","أَكْرَمْتُهُ")] {
            let first = try analysis(text)
            XCTAssertEqual(first.forms.full, subject + "ُ " + verb, text)
            XCTAssertEqual(first.words[0].decision.role, "مبتدأ")
            XCTAssertTrue(first.words[0].decision.uncertain)
            XCTAssertTrue(first.words[0].alternatives.contains(subject + "َ"))
            let other = try analysis(text, choices: [0:subject+"َ"])
            XCTAssertEqual(other.forms.raw, text)
            XCTAssertEqual(other.words[0].decision.role, "مفعول به لفعل محذوف")
            XCTAssertEqual(other.words[0].decision.state, "منصوب")
            XCTAssertNil(other.words[0].governor)
            XCTAssertTrue(other.words[0].decision.reason.contains("اشتغل"))
            XCTAssertFalse(other.words[0].conflict)
            XCTAssertEqual(other.words[1].full, verb)
        }
        let marked = try analysis("زيدًا ضربتُه")
        XCTAssertEqual(marked.words[0].decision.role, "مفعول به لفعل محذوف")
        XCTAssertFalse(marked.words[0].alternatives.contains("زَيْدٌ"))
        for text in ["الكتابَ قرأتُها", "الرسالةَ قرأتُه", "الطالبَ جاءه", "الكتابَ قرأتُ", "الكتابَ. قرأتُه"] {
            XCTAssertNotEqual(try analysis(text).words[0].decision.role, "مفعول به لفعل محذوف", text)
        }
    }

    func testIndependentObjectPronounAndWarning() throws {
        let fronted = try analysis("إياك أحترم")
        XCTAssertEqual(fronted.forms.full, "إِيَّاكَ أَحْتَرِمُ")
        XCTAssertEqual(fronted.words[0].decision.role, "مفعول به مقدم")
        XCTAssertEqual(fronted.words[0].governor, fronted.words[1].id)
        XCTAssertTrue(fronted.words[0].alternatives.contains("إِيَّاكِ"))
        let addressed = try analysis("إياكِ أحترم")
        XCTAssertEqual(addressed.words[0].full, "إِيَّاكِ")
        let warning = try analysis("إياك والكذب")
        XCTAssertEqual(warning.forms.full, "إِيَّاكَ وَالْكَذِبَ")
        XCTAssertTrue(warning.words[0].decision.reason.contains("التحذير"))
        XCTAssertNil(warning.words[0].governor)
        XCTAssertEqual(warning.words[1].decision.state, "منصوب")
        XCTAssertEqual(warning.words[1].parts.first,"وَ")
        for text in ["إياه والكسل", "إياكِ ذهبت", "إياكِ والصدقُ"] {
            XCTAssertFalse(try analysis(text).words[0].decision.reason.contains("التحذير"), text)
        }
    }


    func testNegativePredicateUsesAgreementAndTheWrittenCarrier() throws {
        for (text, subject, predicate) in [
            ("ما الطالبان غائبين","الطَّالِبَانِ","غَائِبَيْنِ"),
            ("ما المعلمون غائبين","الْمُعَلِّمُونَ","غَائِبِينَ"),
            ("ما الرسالتان قصيرتين","الرِّسَالَتَانِ","قَصِيرَتَيْنِ"),
            ("ما الطالبتان غائبتين","الطَّالِبَتَانِ","غَائِبَتَيْنِ")
        ] {
            let a = try analysis(text)
            XCTAssertEqual(a.forms.full, "مَا " + subject + " " + predicate, text)
            XCTAssertEqual(a.words[2].decision.sign, "الياء", text)
            XCTAssertEqual(a.words[2].decision.carrier, predicate.count - 2, text)
            XCTAssertFalse(a.words[2].conflict)
        }
        for (raw, full) in [
            ("ما المعلمات غائباتٍ", "مَا الْمُعَلِّمَاتُ غَائِبَاتٍ"),
            ("ما أنتِ مسافرةً","مَا أَنْتِ مُسَافِرَةً"),
            ("ما هذا بشرا","مَا هَذَا بَشَرًا"),
            ("ما هذا إلا بشر","مَا هَذَا إِلَّا بَشَرٌ"),
            ("ما زيدٌ بقائم","مَا زَيْدٌ بِقَائِمٍ"),
            ("ما الطالب قادم","مَا الطَّالِبُ قَادِمٌ"),
            ("إياك والأسد","إِيَّاكَ وَالْأَسَدَ"),
            ("الطالبات شجعتُهن", "الطَّالِبَاتُ شَجَّعْتُهُنَّ")
        ] {
            XCTAssertEqual(try analysis(raw).forms.full, full, raw)
        }
        let supplied = try analysis("ما هذا بِشْرًا")
        XCTAssertEqual(supplied.words[2].full, "بِشْرًا")
        let incompatible = try analysis("ما الطالبان غائبِينَ")
        XCTAssertNotEqual(incompatible.words[2].decision.role, "خبر ما")
        XCTAssertEqual(incompatible.words[2].full.suffix(3), "بِينَ")
    }


    func testExamplesExplainTheRuleWithoutConvertingOriginalProseIntoAQuote() throws {
        let cases = [
            ("ما المعلم غائبا", 2, "12:31"),
            ("ما المعلمات غائباتٍ", 2, "58:2"),
            ("ما التلميذ إلا مجتهد", 2, "3:144"),
            ("ما الطالب بغائب", 2, "ibn.athir.ba"),
            ("الرسالةَ كتبتُها", 0, "36:39"),
            ("إياك أحترم", 0, "1:5"),
            ("إياكم والكذب", 1, "hisham.warning"),
            ("في النادي", 1, "jawjari.defective"),
            ("لن يخشى", 1, "2:120")
        ]
        for (text, index, id) in cases {
            let output = try analysis(text)
            let word = output.words[index]
            XCTAssertTrue(word.illustrations.map(\.id).contains(id), text + " " + word.full + " " + word.decision.role)
            XCTAssertFalse(word.protected)
            XCTAssertFalse(ArabicWitness.shared.lookup(text).matches.contains { $0.passage.id == id && $0.confirmed })
            XCTAssertEqual(output.forms.raw, text)
        }
        let warning = ArabicWitness.shared.lookup("إياك والأسد")
        let short = try XCTUnwrap(warning.matches.first { $0.passage.id == "hisham.warning" })
        XCTAssertTrue(short.complete)
        XCTAssertFalse(short.confirmed)
        XCTAssertTrue(warning.protectedWords.isEmpty)
    }


    func testQuestionNegationAndPossessiveReadingsOfTheSameLetters() throws {
        let question = try analysis("ما كتب الطالب؟")
        XCTAssertEqual(question.forms.full, "مَا كَتَبَ الطَّالِبُ؟")
        XCTAssertEqual(question.words[0].decision.role, "مفعول به مقدم")
        XCTAssertEqual(question.words[0].decision.pos, "اسم استفهام")
        XCTAssertEqual(question.words[0].governor, question.words[1].id)
        XCTAssertEqual(question.words[2].decision.role, "فاعل")
        XCTAssertTrue(question.words[1].alternatives.contains("كُتُبُ"))
        let books = try analysis(question.forms.raw, choices: [question.words[1].id:"كُتُبُ"])
        XCTAssertEqual(books.forms.full, "مَا كُتُبُ الطَّالِبِ؟")
        XCTAssertEqual(books.words[1].decision.role, "مبتدأ مؤخر")
        XCTAssertEqual(books.words[2].decision.role, "مضاف إليه")
        XCTAssertEqual(books.words[2].governor, books.words[1].id)
        let after = try analysis("ما كتب الطالبِ؟")
        XCTAssertEqual(after.words[1].full, "كُتُبُ")
        let negative = try analysis("ما كتب العامل")
        XCTAssertEqual(negative.forms.full, "مَا كَتَبَ الْعَامِلُ")
        XCTAssertEqual(negative.words[0].decision.role, "ما النافية")
        let passive = try analysis("ما كُتِبَ الدرس")
        XCTAssertEqual(passive.words[0].decision.role, "ما النافية")
        XCTAssertEqual(passive.words[2].decision.role, "نائب فاعل")
        XCTAssertEqual(passive.words[2].full, "الدَّرْسُ")
        for prompt in ["ما قرأتَ؟","ما صنعتَ؟","ما شربتِ؟","ما رأيتَ؟"] {
            let a = try analysis(prompt)
            XCTAssertEqual(a.words[0].decision.role, "مفعول به مقدم", prompt)
            XCTAssertEqual(a.words[0].governor, a.words[1].id)
            XCTAssertFalse(a.words[1].conflict)
        }
        for text in ["ما جاء الطالب؟","ما قرأتُه؟","ما كتبَ الطالبِ؟","ما. كتب المعلم؟"] {
            XCTAssertNotEqual(try analysis(text).words.first?.decision.role, "مفعول به مقدم", text)
        }
    }

    func testConditionalExplainsAnUnwrittenGovernorWithoutAssigningThePrintedVerb() throws {
        for (text, nominal) in [("إذا الشمس أشرقت","الشَّمْسُ"),("إذا القمر ظهر","الْقَمَرُ"),
                                ("إذا المسافر وصل","الْمُسَافِرُ"), ("إذا الضيف أقبل","الضَّيْفُ")] {
            let phrase = try analysis(text)
            XCTAssertEqual(phrase.words[0].full, "إِذَا")
            XCTAssertEqual(phrase.words[1].full, nominal, text)
            XCTAssertEqual(phrase.words[1].decision.role, "فاعل لفعل محذوف")
            XCTAssertNil(phrase.words[1].governor)
            XCTAssertTrue(phrase.words[1].illustrations.map(\.id).contains("84:1"))
            XCTAssertTrue(phrase.words[2].decision.reason.contains("يفسّر"))
        }
        let patient = try analysis("إذا الكتاب كُتِبَ")
        XCTAssertEqual(patient.words[1].decision.role, "نائب فاعل لفعل محذوف")
        XCTAssertEqual(patient.words[1].full, "الْكِتَابُ")
        XCTAssertNil(patient.words[1].governor)
        for text in ["إذا الطالب مجتهد", "إذا وصل المسافر", "إذا الضيفِ أقبل", "إذا الضيف، أقبل",
                     "إذا الطالبَ أكرمتُ", "إذا الطالبان أقبل"] {
            let a = try analysis(text)
            XCTAssertNotEqual(a.words[1].decision.role, "فاعل لفعل محذوف", text)
        }
    }


    func testLamCanSignalAffirmationWithoutAssigningGenitive() throws {
        let stressed = try analysis("إن زيدا لقائم")
        XCTAssertEqual(stressed.forms.full, "إِنَّ زَيْدًا لَقَائِمٌ")
        XCTAssertEqual(stressed.words[1].decision.state,"منصوب")
        XCTAssertEqual(stressed.words[2].decision.role,"خبر إن")
        XCTAssertEqual(stressed.words[2].decision.state,"مرفوع")
        XCTAssertEqual(stressed.words[2].parts,["لَ","قَائِمٌ"])
        XCTAssertTrue(stressed.words[2].decision.reason.contains("المزحلقة"))
        let light = try analysis("إن زيدٌ لقائم")
        XCTAssertEqual(light.forms.full, "إِنْ زَيْدٌ لَقَائِمٌ")
        XCTAssertEqual(light.words[0].decision.role, "إن المخففة")
        XCTAssertEqual(light.words[1].decision.role,"مبتدأ")
        XCTAssertEqual(light.words[2].governor, light.words[1].id)
        XCTAssertTrue(light.words[2].decision.reason.contains("الفارقة"))
        XCTAssertTrue(light.words[2].illustrations.map(\.id).contains("20:63"))
        let ambiguous = try analysis("إن الطالب لمجتهد")
        XCTAssertTrue(ambiguous.words[1].decision.uncertain)
        XCTAssertTrue(ambiguous.words[1].alternatives.contains("الطَّالِبُ"))
        let other = try analysis(ambiguous.forms.raw,choices:[ambiguous.words[1].id:"الطَّالِبُ"])
        XCTAssertEqual(other.forms.full, "إِنِ الطَّالِبُ لَمُجْتَهِدٌ")
        XCTAssertEqual(other.words[1].decision.role,"مبتدأ")
        XCTAssertEqual(try analysis("إن الطالبان لمجتهدان").forms.full, "إِنِ الطَّالِبَانِ لَمُجْتَهِدَانِ")
        XCTAssertEqual(try analysis("إن الطالبين لمجتهدان").forms.full, "إِنَّ الطَّالِبَيْنِ لَمُجْتَهِدَانِ")
        for input in ["إن الكتاب للطالب","إن العامل لِصادقٍ","إن تكتب تنجح","إن الطالب، لمجتهد"] {
            let d = try analysis(input)
            XCTAssertFalse(d.words.last?.decision.reason.contains("الفارقة") == true)
            XCTAssertFalse(d.words.last?.decision.reason.contains("المزحلقة") == true)
        }
    }

    func testKafaDoesNotTurnItsSubjectIntoAnOrdinaryPrepositionalObject() throws {
        for (text, full) in [("كفى بالعلم شرفا","كَفَى بِالْعِلْمِ شَرَفًا"),
                             ("وكفى بالموت واعظا","وَكَفَى بِالْمَوْتِ وَاعِظًا"),
                             ("كفى بزيد شاهدا","كَفَى بِزَيْدٍ شَاهِدًا")] {
            let a = try analysis(text)
            XCTAssertEqual(a.forms.full, full)
            XCTAssertEqual(a.words[0].decision.pos,"فعل ماض")
            XCTAssertEqual(a.words[1].decision.role,"فاعل")
            XCTAssertEqual(a.words[1].decision.state,"مجرور لفظًا مرفوع محلًّا")
            XCTAssertEqual(a.words[1].governor,0)
            XCTAssertEqual(a.words[2].decision.state,"منصوب")
            XCTAssertEqual(a.words[1].illustrations.map(\.id),["4:70"])
            XCTAssertFalse(a.words.contains(where: \.conflict))
        }
        for input in ["مررت بزيد صباحا","كفى بالعلمُ شرفا","كفى زيد صاحبه","كفى بزيد شاهدٌ"] {
            XCTAssertNotEqual(try analysis(input).words[1].decision.state,"مجرور لفظًا مرفوع محلًّا")
        }
    }


    func testLamChoiceChangesMoodAndTheNominalArgumentsTogether() throws {
        for (source, index, verb, state, reason, example, cuts) in [
            ("ليكتب زيد الدرس", 0, "لِيَكْتُبْ", "مجزوم", "لام الأمر", "65:7", [1]),
            ("فليكتب الطالب الدرس", 0, "فَلْيَكْتُبِ", "مجزوم", "لام الأمر", "65:7", [1, 2]),
            ("وليكتب زيد الدرس", 0, "وَلْيَكْتُبْ", "مجزوم", "لام الأمر", "65:7", [1, 2]),
            ("جاء الطالب ليكتب الدرس", 2, "لِيَكْتُبَ", "منصوب", "لام التعليل", "16:44", [1]),
            ("ما كان الطالب ليهمل درسه", 3, "لِيُهْمِلَ", "منصوب", "لام الجحود", "8:33", [1]),
            ("لم يكن الطالب ليكتب الدرس", 3, "لِيَكْتُبَ", "منصوب", "لام الجحود", "8:33", [1]),
            ("إن الطالب ليكتب الدرس", 2, "لَيَكْتُبُ", "مرفوع", "اللام المزحلقة", "16:124", [1])
        ] {
            let result = try analysis(source)
            let word = result.words[index]
            XCTAssertEqual(word.full, verb, source)
            XCTAssertEqual(word.decision.cuts, cuts, source)
            XCTAssertEqual(word.decision.state, state, source)
            XCTAssertEqual(word.decision.carrier, word.source.count - 1, source)
            XCTAssertNil(word.governor, "The attached or implicit operator has no separate word offset")
            XCTAssertTrue(word.decision.reason.contains(reason), word.decision.reason)
            XCTAssertEqual(word.illustrations.map(\.id), [example], source)
            XCTAssertFalse(word.conflict, source)
            if index == 0 {
                let subject = result.words[1]
                XCTAssertEqual(subject.decision.role, "فاعل", source)
                XCTAssertEqual(subject.governor, word.id, source)
                XCTAssertEqual(word.decision.sign, "السكون", source)
            }
            let object = try XCTUnwrap(result.words.last)
            XCTAssertEqual(object.decision.role, "مفعول به", source)
            XCTAssertEqual(object.governor, word.id, source)
            XCTAssertTrue(object.full.hasSuffix("سَ") || object.full.hasSuffix("سَهُ"), source)
        }
    }

    func testBoundLamAndObjectPronounKeepSeparateEndings() throws {
        for (source, index, full, state, carrier, cuts, suffix) in [
            ("فليكتبه زيد", 0, "فَلْيَكْتُبْهُ", "مجزوم", "بْ", [1,2,6], "هُ"),
            ("جاء زيد ليكتبه", 2, "لِيَكْتُبَهُ", "منصوب", "بَ", [1,5], "هُ"),
            ("ما كان الرجل ليعذبهم", 3, "لِيُعَذِّبَهُمْ", "منصوب", "بَ", [1,5], "هُمْ"),
            ("إن الطالب ليكتبه", 2, "لَيَكْتُبُهُ", "مرفوع", "بُ", [1,5], "هُ"),
            ("لم يكن زيد ليدعوه", 3, "لِيَدْعُوَهُ", "منصوب", "وَ", [1,5], "هُ")
        ] {
            let word = try analysis(source).words[index]
            XCTAssertEqual(word.full, full, source)
            XCTAssertEqual(word.carrierCluster, carrier, source)
            XCTAssertEqual(word.decision.state, state, source)
            XCTAssertEqual(word.decision.cuts, cuts, source)
            XCTAssertEqual(word.parts.last, suffix, source)
            XCTAssertTrue(word.decision.reason.contains("مفعول به"), source)
            XCTAssertNil(word.governor, source)
            XCTAssertFalse(word.conflict, source)
        }
        let locked = try analysis("ما كان الرجل لِيُعَذِّبُهُمْ").words[3]
        XCTAssertTrue(locked.full.utf8.elementsEqual("لِيُعَذِّبُهُمْ".utf8))
        XCTAssertTrue(locked.decision.uncertain)
    }

    func testLamDoesNotInventMissingLettersOrChooseAcrossCompetingEvidence() throws {
        let ambiguous = try analysis("ليكتب").words[0]
        XCTAssertTrue(ambiguous.decision.uncertain)
        XCTAssertTrue(([ambiguous.full] + ambiguous.alternatives).contains("لِيَكْتُبْ"))
        XCTAssertTrue(([ambiguous.full] + ambiguous.alternatives).contains("لِيَكْتُبَ"))
        let directed = try analysis("فليكتبوا الدرس")
        XCTAssertEqual(directed.forms.full, "فَلْيَكْتُبُوا الدَّرْسَ")
        XCTAssertEqual(directed.words[0].decision.sign, "حذف النون")
        XCTAssertNil(directed.words[0].decision.carrier)
        let short = try analysis("فليدع زيد")
        XCTAssertEqual(short.words[0].full, "فَلْيَدْعُ")
        XCTAssertEqual(short.words[0].decision.sign, "حذف حرف العلة")
        let weak = try analysis("جاء زيد ليدعو")
        XCTAssertEqual(weak.words[2].full, "لِيَدْعُوَ")
        XCTAssertEqual(weak.words[2].decision.state, "منصوب")
        let estimate = try analysis("إن الطالب ليسعى").words[2]
        XCTAssertEqual(estimate.full, "لَيَسْعَى")
        XCTAssertEqual(estimate.decision.sign, "الضمة المقدرة")
        XCTAssertNil(estimate.decision.carrier)
        let dual = try analysis("جاء الطالبان ليكتبا الدرس")
        XCTAssertEqual(dual.words[2].decision.state, "منصوب")
        XCTAssertEqual(dual.words[2].decision.sign, "حذف النون")
        let subject = try analysis("وليكتب زيد الدرس")
        XCTAssertTrue(subject.words[1].full.hasSuffix("دٌ"))
        let explicit = try analysis("قال الطالب دَرَسَهُ")
        XCTAssertTrue(explicit.words[2].decision.pos.hasPrefix("فعل ماض"))
        XCTAssertEqual(explicit.words[2].full, "دَرَسَهُ")
        let passive = try analysis("فليُكتَب الدرس")
        XCTAssertEqual(passive.words[1].decision.role, "نائب فاعل")
        XCTAssertEqual(passive.words[1].governor, 0)
        for source in ["للطالب كتاب", "للكتب فائدة", "لزيد قلم", "علم ليلى", "سلمت ليوسف"] {
            XCTAssertFalse(try analysis(source).words.contains { $0.decision.reason.contains("لام الأمر") }, source)
        }
        for source in ["إن الطالب لِيكتبَ", "فَلْيكتبُ", "لم يكن زيد ليكتبْ"] {
            let result = try analysis(source)
            let target = try XCTUnwrap(result.words.last)
            XCTAssertTrue(target.full.hasSuffix(String(try XCTUnwrap(source.last))))
            XCTAssertTrue(target.decision.uncertain || !target.decision.hasResolvedRole, source)
        }
    }

    func testOathIsDistinctFromResumptionAndFromBoundPrepositions() throws {
        for (source, initial, parts) in [
            ("والله لقد نجح الطالب", "وَاللَّهِ", ["وَ", "اللَّهِ"]),
            ("تالله لقد نجح الطالب", "تَاللَّهِ", ["تَ", "اللَّهِ"]),
            ("وتالله لقد نجح الطالب", "وَتَاللَّهِ", ["وَ", "تَ", "اللَّهِ"]),
            ("بالله لقد نجح الطالب", "بِاللَّهِ", ["بِ", "اللَّهِ"])
        ] {
            let reading = try analysis(source)
            XCTAssertEqual(reading.words[0].full, initial, source)
            XCTAssertEqual(reading.words[0].parts, parts, source)
            XCTAssertEqual(reading.words[0].decision.state, "مجرور", source)
            XCTAssertTrue(reading.words[0].decision.reason.contains("القسم"), source)
            XCTAssertNil(reading.words[0].governor)
            XCTAssertEqual(reading.words[1].parts, ["لَ", "قَدْ"], source)
            XCTAssertTrue(reading.words[1].decision.role.contains("جواب القسم"), source)
            XCTAssertEqual(reading.words[3].decision.role, "فاعل", source)
            XCTAssertTrue(reading.words[3].full.hasSuffix("بُ"), source)
        }
        let resumed = try analysis("والله غفور")
        XCTAssertEqual(resumed.words[0].decision.role, "مبتدأ")
        XCTAssertEqual(resumed.words[0].full, "وَاللَّهُ")
        XCTAssertFalse(resumed.words[0].decision.reason.contains("القسم"))
        XCTAssertTrue(try analysis("واللهُ لقد نجح الطالب").words[0].full.hasSuffix("هُ"))
        XCTAssertFalse(try analysis("أعوذ بالله").words[1].decision.reason.contains("القسم"))
        XCTAssertFalse(try analysis("لقد نجح الطالب").words[0].decision.role.contains("جواب القسم"))
        let suspended = try analysis("والله")
        XCTAssertTrue(suspended.words[0].decision.uncertain)
        XCTAssertTrue(suspended.words[0].alternatives.contains("وَاللَّهِ"))
        let fronted = try analysis("لله الأمر")
        XCTAssertEqual(fronted.words[1].decision.role, "مبتدأ مؤخر")
        XCTAssertTrue(fronted.words[1].full.hasSuffix("رُ"))
        XCTAssertEqual(try analysis("من الله").forms.full, "مِنَ اللَّهِ")
    }

    func testDefiniteDivineNameKeepsCaseWithoutInventedNunationOrMissingLetters() throws {
        for (phrase, full, i, state) in [
            ("قال الله","قَالَ اللَّهُ",1,"مرفوع"),
            ("إن الله غفور","إِنَّ اللَّهَ غَفُورٌ",1,"منصوب"),
            ("رسول الله","رَسُولُ اللَّهِ",1,"مجرور"),
            ("رحمة الله","رَحْمَةُ اللَّهِ",1,"مجرور"),
            ("بسم الله","بِسْمِ اللَّهِ",1,"مجرور"),
            ("الحمد لله","الْحَمْدُ لِلَّهِ",1,"مجرور"),
            ("سبحان الله","سُبْحَانَ اللَّهِ",1,"مجرور"),
            ("أعوذ بالله","أَعُوذُ بِاللَّهِ",1,"مجرور"),
            ("كفى بالله شهيدا","كَفَى بِاللَّهِ شَهِيدًا",1,"مجرور لفظًا مرفوع محلًّا")
        ] {
            let result = try analysis(phrase)
            XCTAssertEqual(result.forms.full.replacingOccurrences(of:"ٰ",with:""), full, phrase)
            XCTAssertEqual(result.words[i].decision.state, state, phrase)
            XCTAssertFalse(result.words[i].conflict, phrase)
            XCTAssertEqual(result.words[i].decision.carrier, result.words[i].source.count-1, phrase)
            XCTAssertFalse(result.words[i].full.unicodeScalars.contains { "ًٌٍ".unicodeScalars.contains($0) })
        }
        let construct = try analysis("بسم الله")
        XCTAssertEqual(construct.words[0].parts, ["بِ", "سْمِ"])
        XCTAssertEqual(construct.words[1].decision.role,"مضاف إليه")
        let praise = try analysis("الحمد لله")
        XCTAssertTrue(praise.words[1].decision.reason.contains("خبر"))
        XCTAssertEqual(praise.words[1].parts.first,"لِ")
        let absolute = try analysis("سبحان الله")
        XCTAssertEqual(absolute.words[0].decision.role,"مفعول مطلق")
        XCTAssertNil(absolute.words[0].governor)
        let marked = try analysis("قال اللَّهَ")
        XCTAssertTrue(marked.words[1].full.hasSuffix("هَ"))
        let ordinary = try analysis("قال الرسول")
        XCTAssertEqual(ordinary.words[1].decision.role,"فاعل")
        XCTAssertTrue(ordinary.words[1].full.hasSuffix("لُ"))
    }

    func testCognateAccusativePairsTheVerbAndItsSource() throws {
        for (source, action, stem, verbalNoun, root) in [
            ("اجتهد الطالب اجتهادا", "اِجْتَهَدَ", "الطَّالِبُ", "اِجْتِهَادًا", "جهد"),
            ("انكسر الزجاج انكسارا", "اِنْكَسَرَ", "الزُّجَاجُ", "اِنْكِسَارًا", "كسر"),
            ("انتصر الفريق انتصارا", "اِنْتَصَرَ", "الْفَرِيقُ", "اِنْتِصَارًا", "نصر"),
            ("فرح الطفل فرحا", "فَرِحَ", "الطِّفْلُ", "فَرَحًا", "فرح"),
            ("سار المسافر سيرا", "سَارَ", "الْمُسَافِرُ", "سَيْرًا", "سير"),
            ("ارتفع الصوت ارتفاعا", "اِرْتَفَعَ", "الصَّوْتُ", "اِرْتِفَاعًا", "رفع")
        ] {
            let a = try analysis(source)
            XCTAssertEqual(a.forms.full, [action, stem, verbalNoun].joined(separator: " "), source)
            XCTAssertEqual(a.words.map(\.decision.role), ["فعل ماض", "فاعل", "مفعول مطلق"], source)
            let m = a.words[2]
            XCTAssertEqual(m.governor, a.words[0].id, source)
            XCTAssertEqual(m.decision.state, "منصوب", source)
            XCTAssertEqual(m.decision.root, root, source)
            XCTAssertEqual(m.decision.root, a.words[0].decision.root, source)
            XCTAssertTrue(m.decision.reason.contains("توكيد"), source)
            XCTAssertTrue(m.decision.reasonEN.contains("emphas"), source)
            XCTAssertEqual(m.decision.carrier, m.source.count-2, source)
            XCTAssertTrue(a.forms.endings.utf8.suffix("ًا".utf8.count).elementsEqual("ًا".utf8), source)
            XCTAssertFalse(a.forms.internalOnly.contains("ً"), source)
            XCTAssertFalse(a.words.contains(where: \.conflict), source)
        }
    }

    func testObjectAndCognateCanCoexistWithAModifier() throws {
        for (source, verb, object, noun, modifier) in [
            ("أكرم الرجل الضيف إكراما عظيما", "أَكْرَمَ", "الضَّيْفَ", "إِكْرَامًا", "عَظِيمًا"),
            ("استقبل المدير الوفد استقبالا حارا", "اِسْتَقْبَلَ", "الْوَفْدَ", "اِسْتِقْبَالًا", "حَارًّا"),
            ("شرح المعلم الدرس شرحا واضحا", "شَرَحَ", "الدَّرْسَ", "شَرْحًا", "وَاضِحًا"),
            ("قرأ الطالب الكتاب قراءة متأنية", "قَرَأَ", "الْكِتَابَ", "قِرَاءَةً", "مُتَأَنِّيَةً"),
            ("رتب الطالب الكتب ترتيبا حسنا", "رَتَّبَ", "الْكُتُبَ", "تَرْتِيبًا", "حَسَنًا"),
        ] {
            let words = try analysis(source).words
            XCTAssertEqual(words.map(\.decision.role), ["فعل ماض", "فاعل", "مفعول به", "مفعول مطلق", "نعت"], source)
            XCTAssertEqual(words[0].full, verb, source)
            XCTAssertEqual(words[2].full, object, source)
            XCTAssertEqual(words[3].full, noun, source)
            XCTAssertEqual(words[4].full, modifier, source)
            XCTAssertEqual(words[2].governor, words[0].id)
            XCTAssertEqual(words[3].governor, words[0].id)
            XCTAssertEqual(words[4].governor, words[3].id)
            XCTAssertTrue(words[3].decision.reason.contains("النوع"), source)
            XCTAssertEqual(words[3].decision.carrier, words[3].source.count-(noun.hasSuffix("ةً") ? 1 : 2))
            XCTAssertFalse(words.contains(where: \.conflict), source)
        }
    }

    func testCountedOccurrenceAndSupportAlifKeepTheTrueCarrier() throws {
        let dual = try analysis("ضربتُ الكرة ضربتين")
        XCTAssertEqual(dual.words.last?.full, "ضَرْبَتَيْنِ")
        let m = try XCTUnwrap(dual.words.last)
        XCTAssertEqual(m.decision.role, "مفعول مطلق")
        XCTAssertEqual(m.decision.sign, "الياء")
        XCTAssertEqual(m.decision.carrier, 4)
        XCTAssertTrue(m.decision.reason.contains("العدد"))
        XCTAssertEqual(m.governor, dual.words.first?.id)
        XCTAssertEqual(dual.words[1].full, "الْكُرَةَ")
        let other = try analysis("ضربتَ ضربا")
        XCTAssertEqual(other.forms.full, "ضَرَبْتَ ضَرْبًا")
        XCTAssertEqual(other.words.last?.decision.role, "مفعول مطلق")
        let written = "اجتهد الطالب اجتهاداً"
        let placed = try analysis(written)
        XCTAssertEqual(placed.words.last?.decision.role, "مفعول مطلق")
        XCTAssertEqual(placed.words.last?.decision.carrier, 5)
        XCTAssertEqual(placed.forms.full.unicodeScalars.filter { $0 == "ً" }.count, 1)
        XCTAssertTrue(placed.forms.full.utf8.suffix("داً".utf8.count).elementsEqual("داً".utf8))
    }

    func testMotiveIsAReadingWithConditionsAndNotManner() throws {
        for (source, verb, noun) in [
            ("وقف التلميذ احتراما للمعلم", "وَقَفَ", "اِحْتِرَامًا"),
            ("اجتهد الطالب طلبا للعلم", "اِجْتَهَدَ", "طَلَبًا"),
            ("وقف الطالب إجلالا لأستاذه", "وَقَفَ", "إِجْلَالًا"),
            ("سكت الطفل خوفا", "سَكَتَ", "خَوْفًا")
        ] {
            let a = try analysis(source)
            let motive = a.words[2]
            XCTAssertEqual(motive.full, noun, source)
            XCTAssertEqual(motive.decision.role, "مفعول لأجله", source)
            XCTAssertEqual(motive.decision.state, "منصوب", source)
            XCTAssertTrue(motive.decision.uncertain, source)
            XCTAssertTrue(motive.decision.reason.contains("الفاعل"), source)
            XCTAssertTrue(motive.decision.reason.contains("الزمن"), source)
            XCTAssertEqual(motive.governor, a.words[0].id, source)
            XCTAssertEqual(a.words[0].full, verb, source)
            if a.words.count == 4 {
                XCTAssertEqual(a.words[3].decision.state, "مجرور", source)
                XCTAssertNil(a.words[3].governor, source)
                XCTAssertTrue(a.words[3].decision.cuts.contains(1), source)
                XCTAssertTrue(a.words[3].decision.reason.contains("اللام"), source)
            }
        }
        let manner = try analysis("جاء الطالب مجتهدا")
        XCTAssertEqual(manner.words.last?.decision.role, "حال")
        let object = try analysis("رأيت قراءة الطالب")
        XCTAssertEqual(object.words[1].decision.role, "مفعول به")
        for input in ["طلب الطالب العلم طلبا", "أحب الولد اللعب", "جاء الرجل بالكتاب", "قرأت طلبا للطالب"] {
            XCTAssertFalse(try analysis(input).words.contains { $0.decision.role == "مفعول لأجله" }, input)
        }
    }

    func testCognateFrameRejectsFalseMatchesAndManualConflicts() throws {
        for text in ["اجتهِدْ الطالب اجتهادا", "أُكْرِمَ الرجل الضيف إكراما",
                     "انكسر الزجاجُ انكسارٌ", "اجتهد الطالبُ. اجتهادا",
                     "شرح المعلم الدرس شرحُا", "فرح الطفل فرحًا شديدة",
                     "قرأ الطالب الكتاب قراءةٌ متأنية", "الطالب اجتهادا", "كتابة الطالب كتابة",
                     "سار المسافر سيرا إلى", "أكرم الرجل الضيف 123 إكراما عظيما",
                     "طلبتُ كتابة الكتاب", "جاء الطالب مسرعا", "أكرم الرجل الضيف إجلالا"] {
            let a = try analysis(text)
            XCTAssertTrue(a.forms.raw.utf8.elementsEqual(text.utf8))
            XCTAssertFalse(a.words.contains { $0.decision.role == "مفعول مطلق" }, text)
        }
    }

    func testAnUnlikelyActorCanBeOverruledByAnExplicitReading() throws {
        let a = try analysis("شرح الدرس المعلم شرحا")
        XCTAssertEqual(a.forms.full, "شَرَحَ الدَّرْسَ الْمُعَلِّمُ شَرْحًا")
        XCTAssertEqual(a.words[1].decision.role, "مفعول به")
        XCTAssertEqual(a.words[2].decision.role, "فاعل")
        XCTAssertTrue(a.words[1].decision.uncertain)
        let poetic = try analysis("شرح الدرسُ المعلمَ شرحا")
        XCTAssertEqual(poetic.words[1].decision.role, "فاعل")
        XCTAssertEqual(poetic.words[2].decision.role, "مفعول به")
        XCTAssertEqual(poetic.words[3].decision.role, "مفعول مطلق")
        let one = try analysis("أكرم الضيف الرجل إكراما")
        let object = try XCTUnwrap(one.words[1].alternatives.first { $0 == "الضَّيْفَ" })
        let two = try analysis(one.forms.raw, choices: [one.words[1].id: object])
        XCTAssertEqual(two.forms.full, "أَكْرَمَ الضَّيْفَ الرَّجُلُ إِكْرَامًا")
        XCTAssertEqual(two.words[1].decision.role, "مفعول به")
        XCTAssertEqual(two.words[2].decision.role, "فاعل")
        XCTAssertEqual(two.words.last?.decision.root, "كرم")
    }

    func testFeminineVerbAndSubjectTaRemainDistinctWithTheMasdar() throws {
        for (source, past, noun) in [
            ("اجتهدت الطالبة اجتهادا", "اِجْتَهَدَتِ", "الطَّالِبَةُ"),
            ("فرحت البنت فرحا", "فَرِحَتِ", "الْبِنْتُ"),
            ("قرأت المعلمة القصة قراءة", "قَرَأَتِ", "الْمُعَلِّمَةُ"),
            ("اجتهدت هند اجتهادا", "اِجْتَهَدَتْ", "هِنْدٌ")
        ] {
            let report = try analysis(source)
            XCTAssertEqual(report.words[0].full, past, source)
            XCTAssertEqual(report.words[1].full, noun, source)
            XCTAssertEqual(report.words[1].decision.role, "فاعل", source)
            XCTAssertEqual(report.words.last?.decision.role, "مفعول مطلق", source)
            XCTAssertTrue(report.words[0].decision.reason.contains("التأنيث"), source)
        }
        let attached = try analysis("قرأتُ القصة قراءة")
        XCTAssertEqual(attached.forms.full, "قَرَأْتُ الْقِصَّةَ قِرَاءَةً")
        XCTAssertEqual(attached.words[1].decision.role, "مفعول به")
        XCTAssertEqual(attached.words[0].decision.carrier, 2)
        let opposite = try analysis("قرأتِ القصةَ قراءة")
        XCTAssertEqual(opposite.words[0].full, "قَرَأْتِ")
        XCTAssertEqual(opposite.words[1].decision.role, "مفعول به")
    }

    func testLawlaBeforeANounMakesTheReplyLamDistinctFromAPreposition() throws {
        for (source, topic, reply, actor) in [
            ("لولا العلم لهلك الناس", "الْعِلْمُ", "لَهَلَكَ", "النَّاسُ"),
            ("لولا المطر لجف الزرع", "الْمَطَرُ", "لَجَفَّ", "الزَّرْعُ"),
            ("لولا النور لظهر الظلام", "النُّورُ", "لَظَهَرَ", "الظَّلَامُ"),
            ("لولا الطبيب لمات المريض", "الطَّبِيبُ", "لَمَاتَ", "الْمَرِيضُ")
        ] {
            let a = try analysis(source)
            XCTAssertEqual(a.forms.full, ["لَوْلَا", topic, reply, actor].joined(separator: " "), source)
            XCTAssertEqual(a.words[0].decision.role, "حرف امتناع لوجود", source)
            XCTAssertEqual(a.words[1].decision.role, "مبتدأ", source)
            XCTAssertTrue(a.words[1].decision.reason.contains("محذوف"), source)
            XCTAssertEqual(a.words[2].decision.state, "مبني", source)
            XCTAssertEqual(a.words[2].decision.cuts, [1], source)
            XCTAssertTrue(a.words[2].decision.reason.contains("جواب لولا"), source)
            XCTAssertEqual(a.words[3].decision.role, "فاعل", source)
            XCTAssertEqual(a.words[3].governor, a.words[2].id)
            XCTAssertFalse(a.words.contains(where: \.conflict), source)
        }
        for text in ["لولا المطر لِجف الزرع", "لولا العلمِ لهلك الناس", "لولا الطبيب. لمات المريض",
                     "لولا الزرع للمزارع", "لولا المطر لجف الزرع فوق"] {
            let a = try analysis(text)
            XCTAssertFalse(a.words.contains { $0.decision.role == "حرف امتناع لوجود" }, text)
            XCTAssertTrue(a.forms.raw.utf8.elementsEqual(text.utf8))
        }
    }

    func testLawlaOfferingUrgingAndReproachAreNotConditions() throws {
        for source in ["لولا تستغفرون", "لولا تجتهد", "لولا تساعدون الفقير"] {
            let a = try analysis(source)
            XCTAssertEqual(a.words[0].full, "لَوْلَا", source)
            XCTAssertEqual(a.words[0].decision.role, "حرف تحضيض أو عرض", source)
            XCTAssertTrue(a.words[0].decision.uncertain, source)
            XCTAssertEqual(a.words[1].decision.state, "مرفوع", source)
            XCTAssertEqual(a.words[1].decision.sign, source.contains("ون") ? "ثبوت النون" : "الضمة الظاهرة", source)
            XCTAssertNil(a.words[1].governor, source)
        }
        let past = try analysis("لولا اجتهدتَ")
        XCTAssertEqual(past.forms.full, "لَوْلَا اِجْتَهَدْتَ")
        XCTAssertEqual(past.words[0].decision.role, "حرف توبيخ", past.forms.raw)
        XCTAssertTrue(past.words[0].decision.uncertain)
        XCTAssertFalse(try analysis("لولا تجتهدْ").words[0].decision.role.contains("تحضيض"))
    }

    func testRequestAnswerAndCausalFaChangeTheMoodTogether() throws {
        for (source, start, end, mood, sign) in [
            ("اجتهد تنجح", "اِجْتَهِدْ", "تَنْجَحْ", "مجزوم", "السكون"),
            ("اجتهد فتنجح", "اِجْتَهِدْ", "فَتَنْجَحَ", "منصوب", "الفتحة الظاهرة"),
            ("اجتهدي تنجحي", "اِجْتَهِدِي", "تَنْجَحِي", "مجزوم", "حذف النون"),
            ("اجتهدا فتنجحا", "اِجْتَهِدَا", "فَتَنْجَحَا", "منصوب", "حذف النون"),
            ("اجتهدوا تنجحوا", "اِجْتَهِدُوا", "تَنْجَحُوا", "مجزوم", "حذف النون"),
            ("اتق الله تفلح", "اِتَّقِ", "تُفْلِحْ", "مجزوم", "السكون"),
            ("اصبر تظفر", "اِصْبِرْ", "تَظْفَرْ", "مجزوم", "السكون"),
            ("اقرأ الكتاب فتفهم", "اِقْرَأِ", "فَتَفْهَمَ", "منصوب", "الفتحة الظاهرة")
        ] {
            let a = try analysis(source)
            let last = try XCTUnwrap(a.words.last)
            XCTAssertEqual(a.words.first?.full, start, source)
            XCTAssertEqual(last.full, end, source)
            XCTAssertEqual(last.decision.state, mood, source)
            XCTAssertEqual(last.decision.sign, sign, source)
            XCTAssertTrue(last.decision.reason.contains(mood == "مجزوم" ? "جواب الطلب" : "فاء السببية"), source)
            XCTAssertEqual(last.decision.cuts.contains(1), mood == "منصوب", source)
            XCTAssertNil(last.governor, source)
            if a.words.count == 3 { XCTAssertEqual(a.words[1].decision.role, "مفعول به", source) }
        }
        let bare = try analysis("اجتهد تنجح")
        let statement = try XCTUnwrap(bare.words[1].alternatives.first { $0 == "تَنْجَحُ" })
        let other = try analysis(bare.forms.raw, choices: [bare.words[1].id: statement])
        XCTAssertEqual(other.words[1].decision.state, "مرفوع")
        XCTAssertTrue(other.words[1].decision.reason.contains("الاستئناف"))
        let kept = try analysis("اجتهدوا فتنجحون")
        XCTAssertEqual(kept.words[1].decision.state, "مرفوع")
        XCTAssertEqual(kept.words[1].decision.sign, "ثبوت النون")
        let spelling = try analysis("اجتهد فتنجحُ")
        XCTAssertEqual(spelling.words[1].decision.state, "مرفوع")
        for text in ["اجتهد. تنجح", "اجتهد، فتنجح", "اِجْتَهَدَ تنجح", "اجتهدا تنجحوا", "اكتبْ تنام", "اجتهد تنجحَ", "اجتهد الطالب تنجح"] {
            let a = try analysis(text)
            XCTAssertFalse(a.words.contains { $0.decision.reason.contains("جواب الطلب") || $0.decision.reason.contains("فاء السببية") }, text)
        }
    }

    func testHollowAnswerKeepsTheWrittenStemAndAvoidsImpossibleAlternatives() throws {
        for (source, verb, state) in [
            ("اجتهد تفز", "تَفُزْ", "مجزوم"),
            ("اجتهد فتفوز", "فَتَفُوزَ", "منصوب"),
            ("اجتهد تفوز", "تَفُوزُ", "مرفوع"),
            ("اجتهدوا تفوزوا", "تَفُوزُوا", "مجزوم"),
            ("اقرأ تستفد", "تَسْتَفِدْ", "مجزوم"),
            ("اقرأ فتستفيد", "فَتَسْتَفِيدَ", "منصوب")
        ] {
            let d = try XCTUnwrap(analysis(source).words.last)
            XCTAssertEqual(d.full, verb, source)
            XCTAssertEqual(d.decision.state, state, source)
            if verb.hasSuffix("زْ") || verb.hasSuffix("دْ") {
                XCTAssertEqual(d.decision.sign, "السكون", source)
                XCTAssertTrue(d.alternatives.isEmpty, source)
                XCTAssertTrue(d.decision.reason.contains("الأجوف"), source)
            }
        }
        for text in ["اجتهد فتفز", "اقرأ فتستفد", "اجتهد تفزُ", "اقرأ تستفيدْ"] {
            let a = try analysis(text)
            XCTAssertFalse(a.words.contains { $0.decision.reason.contains("فاء السببية")
                || $0.decision.reason.contains("جواب الطلب") }, text)
            XCTAssertEqual(a.forms.raw, text)
        }
    }

    func testAccompanimentRequiresADifferentRoleFromCoordination() throws {
        for (source, governed) in [
            ("سرت والنهر", "وَالنَّهْرَ"),
            ("سرتُ والنيل", "وَالنِّيلَ"),
            ("مشيت والشاطئ", "وَالشَّاطِئَ"),
            ("سار المسافر والسور", "وَالسُّورَ")
        ] {
            let a = try analysis(source)
            let partner = try XCTUnwrap(a.words.last)
            XCTAssertEqual(partner.full, governed, source)
            XCTAssertEqual(partner.decision.role, "مفعول معه", source)
            XCTAssertEqual(partner.decision.state, "منصوب", source)
            XCTAssertEqual(partner.governor, a.words[0].id)
            XCTAssertTrue(partner.decision.reason.contains("المعيّة"), source)
            XCTAssertEqual(partner.decision.cuts.first, 1)
            XCTAssertFalse(partner.conflict)
        }
        let both = try analysis("سار الرجل والضيف")
        XCTAssertEqual(both.words[2].decision.role, "معطوف")
        XCTAssertEqual(both.words[2].full, "وَالضَّيْفُ")
        XCTAssertEqual(both.words[2].governor, both.words[1].id)
        let companion = try XCTUnwrap(both.words[2].alternatives.first { $0 == "وَالضَّيْفَ" })
        let changed = try analysis(both.forms.raw, choices: [both.words[2].id: companion])
        XCTAssertEqual(changed.words[2].decision.role, "مفعول معه")
        XCTAssertEqual(changed.words[2].governor, changed.words[0].id)
        let emphasis = try analysis("سرت أنا وزيد")
        XCTAssertEqual(emphasis.forms.full, "سِرْتُ أَنَا وَزَيْدٌ")
        XCTAssertEqual(emphasis.words[1].decision.role, "توكيد لفظي")
        XCTAssertEqual(emphasis.words[2].decision.role, "معطوف")
        for source in ["سار الرجل والنهرُ", "سرتُ والنهرِ", "سرتُ. والنهر", "كتب الطالب والكتاب", "سرتُ وزارني أخي"] {
            let words = try analysis(source).words
            XCTAssertNotEqual(words.last?.decision.role, "مفعول معه", source)
        }
    }

    func testCircumstantialWawIntroducesAClauseWithItsOwnPredicate() throws {
        for (source, lead, predicate) in [
            ("جاء الرجل وقلبه مطمئن", "وَقَلْبُهُ", "مُطْمَئِنٌّ"),
            ("عاد المسافر ووجهه مشرق", "وَوَجْهُهُ", "مُشْرِقٌ"),
            ("حضر الطالب وهو فرح", "وَهُوَ", "فَرِحٌ"),
            ("جاءت الطالبة وهي مسرورة", "وَهِيَ", "مَسْرُورَةٌ")
        ] {
            let a = try analysis(source)
            XCTAssertEqual(a.words[2].full, lead, source)
            XCTAssertEqual(a.words[3].full, predicate, source)
            XCTAssertEqual(a.words[2].decision.role, "مبتدأ", source)
            XCTAssertEqual(a.words[3].decision.role, "خبر", source)
            XCTAssertEqual(a.words[3].governor, a.words[2].id, source)
            XCTAssertEqual(a.words[2].decision.cuts.first, 1)
            XCTAssertTrue(a.words[2].decision.reason.contains("في محل نصب حال"), source)
            XCTAssertTrue(a.words[2].decision.uncertain, source)
            XCTAssertTrue(a.words[2].decision.reason.contains("الاستئناف"), source)
        }
        for s in ["جاء الرجل وهي مسرورة", "جاء الرجل ووجهُه مشرقًا", "جاء الرجل. وقلبه مطمئن", "جاء الرجل وقلبه"] {
            XCTAssertFalse(try analysis(s).words.contains { $0.decision.reason.contains("في محل نصب حال") }, s)
        }
    }

    func testACommandCannotInventTheSeatOfHamza() throws {
        for (raw, command, reply) in [
            ("اقرئي تفهمي", "اِقْرَئِي", "تَفْهَمِي"),
            ("اقرآ تفهما", "اِقْرَآ", "تَفْهَمَا"),
            ("اقرؤوا فتفهموا", "اِقْرَؤُوا", "فَتَفْهَمُوا")
        ] {
            let a = try analysis(raw)
            XCTAssertEqual(a.forms.full, command + " " + reply, raw)
            XCTAssertEqual(a.words[0].decision.sign, "حذف النون")
            XCTAssertEqual(a.words[1].decision.sign, "حذف النون")
            XCTAssertTrue(a.forms.raw.utf8.elementsEqual(raw.utf8))
        }
        for (raw, action) in [("لولا تقرآن", "تَقْرَآنِ"), ("لولا تقرؤون", "تَقْرَؤُونَ"), ("لولا تقرئين", "تَقْرَئِينَ")] {
            let a = try analysis(raw)
            XCTAssertEqual(a.words[1].full, action)
            XCTAssertEqual(a.words[1].decision.sign, "ثبوت النون")
        }
        for raw in ["اقرأي تفهمي", "اقرأا تفهما", "اقرأوا فتفهموا", "لولا تقرأان"] {
            let a = try analysis(raw)
            XCTAssertFalse(a.words.contains { $0.decision.reason.contains("جواب الطلب") ||
                $0.decision.reason.contains("فاء السببية") || $0.decision.role.contains("تحضيض") }, raw)
            XCTAssertTrue(a.forms.raw.utf8.elementsEqual(raw.utf8))
        }
    }

    func testWeakMovementBeforeFeminineTaDoesNotRequireAWrittenAlif() throws {
        let a = try analysis("مشت البنت والشاطئ")
        XCTAssertEqual(a.forms.full, "مَشَتِ الْبِنْتُ وَالشَّاطِئَ")
        XCTAssertEqual(a.words[0].decision.sign, "الفتح المقدر")
        XCTAssertNil(a.words[0].decision.carrier)
        XCTAssertTrue(a.words[0].decision.reason.contains("الألف"))
        XCTAssertEqual(a.words[2].decision.role, "مفعول معه")
        let malformed = try analysis("مشىت البنت والشاطئ")
        XCTAssertFalse(malformed.words.contains { $0.decision.role == "مفعول معه" })
        XCTAssertEqual(malformed.forms.raw, "مشىت البنت والشاطئ")
    }

    func testClauseIllustrationsAreLocalAndNeverPromoteNewWritingIntoACitation() throws {
        for (source, index, ids) in [
            ("اجتهد الطالب اجتهادا", 2, ["4:164"]),
            ("فرح الطفل فرحا شديدا", 2, ["48:1"]),
            ("ضربتُ الكرة ضربتين", 2, ["69:14"]),
            ("وقف المعلم احتراما للضيف", 2, ["17:31"]),
            ("لولا الطبيب لمات المريض", 0, ["2:251", "22:40"]),
            ("لولا تجتهد", 0, ["27:46"]),
            ("اجتهد تنجح", 1, ["14:31"]),
            ("اقرأ فتفهم", 1, ["20:81", "63:10"]),
            ("سرت والنهر", 1, ["10:71"]),
            ("جاء الرجل وهو فرح", 2, ["4:43"])
        ] {
            let a = try analysis(source)
            let word = a.words[index]
            XCTAssertEqual(word.illustrations.map(\.id), ids, source)
            XCTAssertFalse(word.protected, source)
            XCTAssertNil(a.commentary(for: word), source)
            XCTAssertNil(a.protectedVerse, source)
            for passage in word.illustrations {
                XCTAssertNotNil(passage.locus, source)
                XCTAssertNotNil(passage.note?.analysisSource, source)
                XCTAssertNotNil(passage.note?.analysisReference, source)
                XCTAssertFalse(passage.text.isEmpty)
            }
        }
        let statement = try analysis("اجتهد تنجحُ")
        XCTAssertTrue(statement.words[1].illustrations.isEmpty)
        let plain = try analysis("سار الرجل والضيفُ")
        XCTAssertFalse(plain.words[2].illustrations.contains { $0.id == "10:71" })
    }

}
