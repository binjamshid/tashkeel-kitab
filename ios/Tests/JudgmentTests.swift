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
                              ("رأيت المعلمات", "تِ"), ("رأيت طالبات", "تٍ"),
                              ("لن يكتب", "بَ"), ("لم يكتب", "بْ"), ("كُتِبَ الدرس", "سُ")] {
            // The host may contain unmarked context typed with another keyboard.
            let direct = try XCTUnwrap(engine.keyboardForms(for: text, scorer: scorer, predictor: keys))
            XCTAssertTrue(direct.full.hasSuffix(final), direct.full)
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

    func testCaseChoosesAWholeExclamationParse() throws {
        for (input, middle, final, role) in [
            ("ما أحسن زيدا!", "أَحْسَنَ", "زَيْدًا", "مفعول به"),
            ("ما أحسن زيدٍ؟", "أَحْسَنُ", "زَيْدٍ", "مضاف إليه"),
            ("ما أحسن زيدٌ", "أَحْسَنَ", "زَيْدٌ", "فاعل"),
            ("ما أحسن زيدُ!", "أَحْسَنَ", "زَيْدُ", "فاعل"),
            ("ما أعظم الإنسان!", "أَعْظَمَ", "الْإِنْسَانَ", "مفعول به"),
            ("ما أكثر النجوم!", "أَكْثَرَ", "النُّجُومَ", "مفعول به"),
            ("ما أسعد الطفل!", "أَسْعَدَ", "الطِّفْلَ", "مفعول به"),
            ("ما أجمل الشجرتين!", "أَجْمَلَ", "الشَّجَرَتَيْنِ", "مفعول به"),
            ("ما أجمل الشجرتين؟", "أَجْمَلُ", "الشَّجَرَتَيْنِ", "مضاف إليه")
        ] {
            let r = try analyze(input)
            XCTAssertEqual(r.words[1].full, middle, input)
            XCTAssertEqual(r.words[2].full, final, input)
            XCTAssertEqual(r.words[2].decision.role, role, input)
            XCTAssertEqual(r.words[2].governor, r.words[1].id, input)
            if input.contains("الشجرتين") {
                XCTAssertEqual(r.words[2].decision.sign, "الياء")
                XCTAssertEqual(r.words[2].decision.carrier, 6)
            }
        }
    }

    func testQuantificationAndTimeAreNotCommands() throws {
        let recurring = try analyze("يذهب إلى المدرسة كل يوم")
        XCTAssertEqual(recurring.words[3].full, "كُلَّ")
        XCTAssertEqual(recurring.words[3].decision.role, "ظرف زمان")
        XCTAssertEqual(recurring.words[3].governor, recurring.words[0].id)
        XCTAssertEqual(recurring.words[4].full, "يَوْمٍ")
        XCTAssertEqual(recurring.words[4].decision.role, "مضاف إليه")
        for (word, role, reading) in [
            ("جاء كل طالب", "فاعل", "كُلُّ"),
            ("قرأت كل كتاب", "مفعول به", "كُلَّ"),
            ("في كل مدينة", "اسم مجرور", "كُلِّ")
        ] {
            let r = try analyze(word)
            XCTAssertEqual(r.words[1].decision.role, role, word)
            XCTAssertEqual(r.words[1].full, reading, word)
            XCTAssertEqual(r.words[2].decision.role, "مضاف إليه", word)
        }
        for phrase in ["سافر زيد صباحا", "عاد المسافر مساء", "ذهب الطالب يوم الجمعة"] {
            let r = try analyze(phrase)
            XCTAssertEqual(r.words[2].decision.role, "ظرف زمان", phrase)
            XCTAssertEqual(r.words[2].decision.state, "منصوب", phrase)
        }
        let explicit = try analyze("كُلْ طعامك")
        XCTAssertEqual(explicit.words[0].decision.pos, "فعل أمر")
        XCTAssertEqual(explicit.words[1].decision.role, "مفعول به")
        let ambiguous = try analyze("كل")
        XCTAssertTrue(ambiguous.words[0].decision.uncertain)
        XCTAssertTrue(ambiguous.words[0].alternatives.contains("كُلْ") || ambiguous.words[0].full == "كُلْ")
    }

    func testTheCopulaHasMoodAndRetainsItsArguments() throws {
        for (input, form, mood) in [
            ("لم يكن الطالب غائبا", "يَكُنِ", "مجزوم"),
            ("لن يكون الطالب غائبا", "يَكُونَ", "منصوب"),
            ("لم يَكُنْ الطالب غائبا", "يَكُنْ", "مجزوم"),
            ("لم تكن الطالبة غائبة", "تَكُنِ", "مجزوم")
        ] {
            let r = try analyze(input)
            let v = r.words[1]
            XCTAssertEqual(v.full, form, input)
            XCTAssertEqual(v.decision.state, mood, input)
            XCTAssertEqual(v.governor, r.words[0].id, input)
            XCTAssertEqual(r.words[2].decision.role, "اسم كان", input)
            XCTAssertEqual(r.words[2].decision.state, "مرفوع", input)
            XCTAssertEqual(r.words[3].decision.role, "خبر كان", input)
            XCTAssertEqual(r.words[3].decision.state, "منصوب", input)
            XCTAssertEqual(r.words[3].governor, v.id, input)
        }
        let suffix = try analyze("لم أكن غائبا")
        XCTAssertEqual(suffix.words[2].decision.role, "خبر كان")
        XCTAssertEqual(suffix.words[2].full, "غَائِبًا")
        XCTAssertEqual(try analyze("لم يكن").words[1].full, "يَكُنْ")
        let incompatible = try analyze("لم يكون الرجل غائبا")
        XCTAssertTrue(incompatible.words[1].decision.uncertain)
        XCTAssertEqual(incompatible.words[1].source, "يكون")
    }

    func testEmphasisRequiresAgreementWithItsAntecedent() throws {
        for (input, ending, state) in [
            ("جاء المدير نفسه", "سُهُ", "مرفوع"),
            ("رأيت المدير نفسه", "سَهُ", "منصوب"),
            ("على المدير نفسه", "سِهِ", "مجرور"),
            ("حضرت المعلمة نفسها", "سُهَا", "مرفوع"),
            ("عاد الطلاب كلهم", "لُّهُمْ", "مرفوع"),
            ("شاهدت الطلاب جميعهم", "عَهُمْ", "منصوب")
        ] {
            let r = try analyze(input)
            let w = r.words[2]
            XCTAssertTrue(w.full.hasSuffix(ending), r.forms.full)
            XCTAssertEqual(w.decision.state, state, input)
            XCTAssertEqual(w.decision.role, "توكيد معنوي", input)
            XCTAssertEqual(w.governor, r.words[1].id, input)
        }
        XCTAssertNotEqual(try analyze("جاء المدير نفسها").words[2].decision.role, "توكيد معنوي")
        XCTAssertNotEqual(try analyze("نظر في عينه").words[2].decision.role, "توكيد معنوي")
        XCTAssertEqual(try analyze("جاء الطلاب جميعا").words[2].decision.role, "حال")
    }

    func testVocativeAndFollowingNoun() throws {
        for (input, form) in [("يا أيها الرجل", "أَيُّهَا"), ("يا أيتها المعلمة", "أَيَّتُهَا"),
                               ("يا أيها المسافرون", "أَيُّهَا")] {
            let r = try analyze(input)
            XCTAssertEqual(r.words[1].full, form, input)
            XCTAssertEqual(r.words[1].decision.role, "منادى", input)
            XCTAssertEqual(r.words[1].decision.state, "مبني في محل نصب", input)
            XCTAssertEqual(r.words[2].decision.state, "مرفوع", input)
            XCTAssertEqual(r.words[2].governor, r.words[1].id, input)
            XCTAssertEqual(r.words[2].decision.role, "تابع المنادى", input)
        }
        XCTAssertEqual(try analyze("يا طالب اجتهد").words[1].full, "طَالِبُ")
        XCTAssertEqual(try analyze("يا طالب العلم اجتهد").words[1].full, "طَالِبَ")
        XCTAssertEqual(try analyze("يا طالبا اجتهد").words[1].full, "طَالِبًا")
    }

    func testExceptionAndRestrictionAreDifferentStructures() throws {
        let complete = try analyze("ما جاء القوم إلا زيدٌ")
        XCTAssertEqual(complete.words[4].decision.role, "بدل")
        XCTAssertEqual(complete.words[4].governor, complete.words[2].id)
        XCTAssertEqual(complete.words[4].decision.state, "مرفوع")
        let acc = try analyze("ما جاء القوم إلا زيدا")
        XCTAssertEqual(acc.words[4].decision.role, "مستثنى")
        XCTAssertEqual(acc.words[4].full, "زَيْدًا")
        let partial = try analyze("ما جاء إلا زيد")
        XCTAssertEqual(partial.words[3].decision.role, "فاعل")
        let preposition = try analyze("مررت بغير رجل")
        XCTAssertEqual(preposition.words[1].full, "بِغَيْرِ")
        XCTAssertEqual(preposition.words[2].full, "رَجُلٍ")
        let other = try analyze("حضر الطلاب غير زيد")
        XCTAssertEqual(other.words[2].full, "غَيْرَ")
        XCTAssertEqual(other.words[2].decision.role, "مستثنى")
        XCTAssertEqual(other.words[3].full, "زَيْدٍ")
    }

    func testPraiseAndBlameVersusAnAnswer() throws {
        for (input, first) in [("نعم الخلق الصدق", "نِعْمَ"), ("بئس الخلق الكذب", "بِئْسَ")] {
            let r = try analyze(input)
            XCTAssertEqual(r.words[0].full, first)
            XCTAssertEqual(r.words[1].full, "الْخُلُقُ")
            XCTAssertEqual(r.words[1].decision.role, "فاعل")
            XCTAssertEqual(r.words[2].decision.state, "مرفوع")
            XCTAssertEqual(r.words[2].decision.role, first == "نِعْمَ" ? "المخصوص بالمدح" : "المخصوص بالذم")
        }
        let praise = try analyze("حبذا الصدق")
        XCTAssertEqual(praise.words[0].full, "حَبَّذَا")
        XCTAssertEqual(praise.words[0].parts, ["حَبَّ", "ذَا"])
        XCTAssertEqual(praise.words[1].full, "الصِّدْقُ")
        XCTAssertEqual(praise.words[1].decision.role, "المخصوص بالمدح")
        XCTAssertNotEqual(try analyze("نَعَمْ الرجل حاضر").words[0].full, "نِعْمَ")
    }

    func testInterrogativeAndExclamatoryCount() throws {
        let many = try analyze("كم كتاب قرأت!")
        XCTAssertEqual(many.words[0].decision.role, "كم الخبرية")
        XCTAssertEqual(many.words[1].full, "كِتَابٍ")
        XCTAssertEqual(many.words[1].decision.state, "مجرور")
        let q = try analyze("كم كتابا قرأت؟")
        XCTAssertEqual(q.words[0].decision.role, "اسم استفهام")
        XCTAssertEqual(q.words[1].full, "كِتَابًا")
        XCTAssertEqual(q.words[1].decision.state, "منصوب")
        let howMany = try analyze("كم صفحة قرأت")
        XCTAssertTrue(howMany.words[0].decision.uncertain)
        XCTAssertTrue(howMany.words[1].alternatives.contains("صَفْحَةٍ") || howMany.words[1].full == "صَفْحَةٍ")
        let supplied = try analyze("كم صفحةٍ قرأت؟")
        XCTAssertEqual(supplied.words[0].decision.role, "كم الخبرية")
        XCTAssertTrue(supplied.words[0].decision.uncertain)
    }

    func testRadicalTaAndProductiveCommands() throws {
        for (sentence, target) in [("نبت الزرع", "نَبَتَ"), ("مات الرجل", "مَاتَ"),
                                   ("حضرت المعلمة", "حَضَرَتِ"), ("كتبت الطالبة الدرس", "كَتَبَتِ")] {
            let r = try analyze(sentence)
            XCTAssertEqual(r.words[0].full, target, sentence)
            XCTAssertEqual(r.words[1].decision.role, "فاعل", sentence)
        }
        for (person, command, expected) in [
            ("أيها الطلاب", "اجتهدوا", "اِجْتَهِدُوا"), ("أيتها الطالبة", "اجتهدي", "اِجْتَهِدِي"),
            ("أيها الطالبان", "اجتهدا", "اِجْتَهِدَا")
        ] {
            let r = try analyze("يا " + person + " " + command)
            XCTAssertEqual(r.words[3].decision.pos, "فعل أمر")
            XCTAssertEqual(r.words[3].decision.sign, "حذف النون")
            XCTAssertEqual(r.words[3].full, expected)
        }
        XCTAssertEqual(try analyze("اجْتَهَدُوا").words[0].decision.pos, "فعل ماض")
    }

    func testScopedQuantifiersAndNominalHomographs() throws {
        let all = try analyze("كل الطالبات مجتهدات")
        XCTAssertEqual(all.words[0].full, "كُلُّ")
        XCTAssertEqual(all.words[1].decision.role, "مضاف إليه")
        XCTAssertEqual(all.words[2].decision.role, "خبر")
        XCTAssertEqual(all.words[2].full, "مُجْتَهِدَاتٌ")
        let front = try analyze("كل يوم أقرأ")
        XCTAssertEqual(front.words[0].full, "كُلَّ")
        XCTAssertEqual(front.words[0].governor, front.words[2].id)
        let command = try analyze("كُلِ الطعام")
        XCTAssertEqual(command.words[0].decision.pos, "فعل أمر")
        XCTAssertEqual(command.words[0].full, "كُلِ")
        XCTAssertEqual(command.words[1].decision.role, "مفعول به")
        XCTAssertEqual(try analyze("رأيت العين نفسها").words[2].full, "نَفْسَهَا")
        let nested = try analyze("كتب المعلم شرح الدرس")
        XCTAssertEqual(nested.words[2].decision.role, "مفعول به")
        XCTAssertEqual(nested.words[2].full, "شَرْحَ")
        XCTAssertEqual(nested.words[3].decision.role, "مضاف إليه")
        let explicit = try analyze("شَرَحَ المعلم الدرس")
        XCTAssertEqual(explicit.words[0].decision.pos, "فعل ماض")
        let negative = try analyze("لا طالب علم مذموم")
        XCTAssertEqual(negative.words[1].full, "طَالِبَ")
        XCTAssertEqual(negative.words[2].full, "عِلْمٍ")
        XCTAssertEqual(negative.words[2].decision.role, "مضاف إليه")
        XCTAssertEqual(negative.words[3].decision.role, "خبر لا")
    }

    func testTwoFormsOfWonderAndOrdinaryCommands() throws {
        for (source, form, governed) in [
            ("أكرم بزيد!", "أَكْرِمْ", "بِزَيْدٍ"),
            ("أحسن بالصديق!", "أَحْسِنْ", "بِالصَّدِيقِ"),
            ("أعظم بالأمانة!", "أَعْظِمْ", "بِالْأَمَانَةِ")
        ] {
            let r = try analyze(source)
            XCTAssertEqual(r.words[0].full, form)
            XCTAssertEqual(r.words[0].decision.role, "فعل التعجب")
            XCTAssertEqual(r.words[1].full, governed)
            XCTAssertEqual(r.words[1].decision.role, "فاعل")
            XCTAssertEqual(r.words[1].decision.state, "مجرور لفظًا مرفوع محلًّا")
            XCTAssertEqual(r.words[1].governor, r.words[0].id)
        }
        XCTAssertNotEqual(try analyze("أَكْرَمَ بزيد").words[0].decision.role, "فعل التعجب")
        XCTAssertNotEqual(try analyze("أكرم بكر الضيف").words[0].decision.role, "فعل التعجب")
        XCTAssertEqual(try analyze("أَكْرِمْ زيدا").words[1].decision.role, "مفعول به")
        let wonder = try analyze("ما أجملها!")
        XCTAssertEqual(wonder.words[1].full, "أَجْمَلَهَا")
        XCTAssertEqual(wonder.words[1].decision.role, "فعل التعجب")
        XCTAssertEqual(wonder.words[1].decision.carrier, 3)
        XCTAssertEqual(wonder.words[1].parts, ["أَجْمَلَ", "هَا"])
        let question = try analyze("ما أجملُها؟")
        XCTAssertEqual(question.words[1].full, "أَجْمَلُهَا")
        XCTAssertEqual(question.words[1].decision.role, "مبتدأ مؤخر")
        XCTAssertTrue(try analyze("ما أجملها").words[1].decision.uncertain)
    }
}
