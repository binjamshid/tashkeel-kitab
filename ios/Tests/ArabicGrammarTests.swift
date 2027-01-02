import Foundation
import XCTest

final class ArabicGrammarTests: XCTestCase {
    func testSolarAssimilationNeverCombinesSukunAndShaddaFromDifferentCandidates() throws {
        for (raw, fallback, position) in [("الشفق", "الْشْفَقُ", 2),
                                           ("بالشفق", "بِالْشْفَقِ", 3),
                                           ("الضجيج", "الْضْجِيجُ", 2)] {
            let d = try XCTUnwrap(parse(raw, baseline: [fallback]).first)
            let units = try XCTUnwrap(ArabicMarks.units(d.reading))
            XCTAssertTrue(units[position].contains("ّ"), raw)
            XCTAssertFalse(units[position].contains("ْ"), raw)
            XCTAssertNotNil(ArabicMarks.merge(raw, d.reading, carrier: d.carrier))
            XCTAssertTrue(ArabicSelection.labels(d.reading).allSatisfy { (0..<15).contains($0) })
        }
        let locked = try XCTUnwrap(parse("الشْفق", baseline: ["الشَّفَقُ"]).first)
        let units = try XCTUnwrap(ArabicMarks.units(locked.reading))
        XCTAssertTrue(units[2].contains("ْ"))
        XCTAssertFalse(units[2].contains("ّ"))
        XCTAssertTrue(locked.uncertain)
        let doubled = try XCTUnwrap(parse("الشّفق", baseline: ["الشْفَقُ"]).first)
        let doubledUnits = try XCTUnwrap(ArabicMarks.units(doubled.reading))
        XCTAssertTrue(doubledUnits[2].contains("ّ"))
        XCTAssertFalse(doubledUnits[2].contains("ْ"))
        XCTAssertEqual(doubledUnits[2].filter { $0 == "ّ" }.count, 1)
    }

    func testAttachedPrepositionDoesNotGiveDemonstrativesNunation() throws {
        for (raw, expected, cuts) in [
            ("بذلك", "بِذَلِكَ", [1]), ("لهذه", "لِهَذِهِ", [1]),
            ("كذلك", "كَذَلِكَ", [1]), ("لهؤلاء", "لِهَؤُلَاءِ", [1]),
            ("وبهذا", "وَبِهَذَا", [1, 2]), ("فبتلك", "فَبِتِلْكَ", [1, 2]),
            ("بأولئك", "بِأُولَئِكَ", [1])
        ] {
            let d = try XCTUnwrap(parse(raw).first)
            XCTAssertEqual(d.reading, expected, raw)
            XCTAssertEqual(d.pos, "اسم إشارة")
            XCTAssertEqual(d.state, "مبني في محل جر")
            XCTAssertNil(d.carrier)
            XCTAssertEqual(d.cuts, cuts)
            XCTAssertTrue(d.linkedReading)
        }
        let phrase = parse("لهذا الطالب")
        XCTAssertEqual(phrase[1].reading, "الطَّالِبِ")
        XCTAssertEqual(phrase[1].governor, 0)
        XCTAssertTrue(parse("بذلكِ")[0].reading.hasSuffix("كِ"))
        XCTAssertNotEqual(parse("الكتاب")[0].pos,"اسم إشارة")
    }

    func testMasculineNamesWithFeminineFormAreDiptotes() {
        for (raw, expected) in [("حمزة","حَمْزَةَ"),("طلحة","طَلْحَةَ"),("أسامة","أُسَامَةَ"),
                                ("حذيفة","حُذَيْفَةَ"),("معاوية","مُعَاوِيَةَ"),("قتادة","قَتَادَةَ")] {
            let d = parse("عن " + raw)[1]
            XCTAssertEqual(d.state, "مجرور", raw)
            XCTAssertEqual(d.reading, expected, raw)
            XCTAssertTrue(d.sign.contains("الفتحة"), raw)
            XCTAssertEqual(parse("ب" + raw)[0].reading, "بِ" + expected)
        }
        XCTAssertTrue(parse("في مدينة")[1].reading.hasSuffix("ةٍ"))
        XCTAssertTrue(parse("عن حمزةٍ")[1].reading.hasSuffix("ةٍ"))
    }

    func testPendingGenitiveNeedsMorphologicalSupportForAnAlternateSign() throws {
        func propose(_ raw: String, local: String, full: String, score: Float = 0.98) throws -> ArabicGrammar.Decision? {
            let d = try XCTUnwrap(parse("في " + raw).last)
            let reading = ArabicSentence.Reading(full: full, probabilities: Array(repeating:score, count:raw.count), next:nil)
            return ArabicGrammar.pendingGenitive(raw, local:local, decision:d, proposal:reading)
        }
        let year = try XCTUnwrap(propose("عام", local:"عَامٍ", full:"عَامِ"))
        XCTAssertEqual(year.state,"مجرور")
        XCTAssertTrue(year.uncertain)
        XCTAssertTrue(year.alternatives.contains("عَامٍ"))
        XCTAssertNil(try propose("عام", local:"عَامٍ", full:"عَامِ", score:0.42))
        XCTAssertNil(try propose("عامٍ", local:"عَامٍ", full:"عَامِ"))
        XCTAssertNil(try propose("عام", local:"عَامٍ", full:"عَامُ"))
        let active = try XCTUnwrap(propose("المشاركين", local:"الْمُشَارِكِينِ", full:"الْمُشَارِكِينَ"))
        XCTAssertEqual(active.carrier, "المشاركين".count-2)
        XCTAssertEqual(active.sign,"الياء")
        let long = try XCTUnwrap(propose("الماضي", local:"الْمَاضِيِ", full:"الْمَاضِي"))
        XCTAssertNil(long.carrier)
        XCTAssertEqual(long.sign,"الكسرة المقدرة")
        XCTAssertNil(try propose("العين", local:"الْعَيْنِ", full:"الْعَيْنَ"))
        XCTAssertNil(try propose("اليقين", local:"الْيَقِينِ", full:"الْيَقِينَ"))
        XCTAssertNil(try propose("كتابه", local:"كِتَابِهِ", full:"كِتَابُهُ"))
    }

    private func parse(_ text: String, baseline: [String] = []) -> [ArabicGrammar.Decision] {
        let words = text.split(separator: " ").map(String.init)
        let result = ArabicGrammar.analyze(words, baseline: baseline)
        XCTAssertEqual(result.count, words.count)
        for (i, item) in result.enumerated() {
            let original = words[i].unicodeScalars
            let output = item.reading.unicodeScalars
            let marks = Set("ًٌٍَُِّْٰ".unicodeScalars)
            XCTAssertEqual(original.filter { !marks.contains($0) }, output.filter { !marks.contains($0) })
            var remaining = output.makeIterator()
            for scalar in original {
                var found = false
                while let next = remaining.next() {
                    if next == scalar { found = true; break }
                }
                XCTAssertTrue(found, "\(words[i]) lost \(scalar) in \(item.reading)")
            }
            XCTAssertTrue(
                [
                    item.pos, item.posEN, item.role, item.roleEN, item.state, item.stateEN,
                    item.sign, item.signEN, item.reason, item.reasonEN,
                ].allSatisfy { !$0.isEmpty })
            if let head = item.governor { XCTAssertTrue(words.indices.contains(head) && head != i) }
            if let carrier = item.carrier {
                XCTAssertTrue((0..<original.filter { !marks.contains($0) }.count).contains(carrier))
            }
        }
        return result
    }

    // The 28 word/letter probes in docs/qa/offline/endings.tsv, including the
    // two suffix vowels. Keep the table local for device tests without repo access.
    func testEndingProbesWithAndWithoutMisleadingFinalVowels() {
        let probes: [(String, Int, Int, String)] = [
            ("جاء الطالب", 1, -1, "بُ"), ("رأيت الطالب", 1, -1, "بَ"), ("على الطالب", 1, -1, "بِ"),
            ("كَتَبَ الطالب الدرس", 1, -1, "بُ"), ("كَتَبَ الطالب الدرس", 2, -1, "سَ"),
            ("كُتِبَ الدرس", 1, -1, "سُ"), ("إن الطالب مجتهد", 1, -1, "بَ"),
            ("إن الطالب مجتهد", 2, -1, "دٌ"), ("كان الطالب مجتهدا", 1, -1, "بُ"),
            ("كان الطالب مجتهدا", 2, -2, "دً"), ("هذا كتاب الطالب", 1, -1, "بُ"),
            ("هذا كتاب الطالب", 2, -1, "بِ"), ("قرأت كتابه", 1, -2, "بَ"),
            ("قرأت كتابه", 1, -1, "هُ"), ("في كتابه", 1, -2, "بِ"), ("في كتابه", 1, -1, "هِ"),
            ("مررت بأحمد", 1, -1, "دَ"), ("رأيت الطالبات", 1, -1, "تِ"),
            ("جاء الطالبان", 1, -1, "نِ"), ("نجح المهندسون", 1, -1, "نَ"),
            ("لن يكتب", 1, -1, "بَ"), ("لم يكتب", 1, -1, "بْ"),
            ("كُتِبَ الدرسُ", 1, -1, "سُ"), ("جاء الطالب المجتهد", 2, -1, "دُ"),
            ("في كتاب الطالب", 1, -1, "بِ"), ("الطالب حاضر", 0, -1, "بُ"),
            ("جاء الطالب ثم رأيت الطالب", 1, -1, "بُ"), ("جاء الطالب ثم رأيت الطالب", 4, -1, "بَ"),
        ]
        XCTAssertEqual(probes.count, 28)
        for (input, index, offset, expected) in probes {
            let wrong = input.split(separator: " ").map { String($0) + "ِ" }
            for baseline in [[], wrong] {
                let decision = parse(input, baseline: baseline)[index]
                let letters = Array(decision.reading)
                XCTAssertEqual(String(letters[letters.count + offset]), expected, input + " → " + decision.reading)
            }
        }
    }

    func testVoiceConstraintsAndNonInitialGovernors() {
        let passive = parse("كُتِبَ الدرس", baseline: ["كَتَبَ", "الدَّرْسِ"])
        XCTAssertEqual(passive.map(\.reading), ["كُتِبَ", "الدَّرْسُ"])
        XCTAssertEqual(passive[1].role, "نائب فاعل")
        XCTAssertEqual(passive[1].governor, 0)
        XCTAssertEqual(passive[1].sign, "الضمة الظاهرة")
        XCTAssertFalse(passive[1].uncertain)
        XCTAssertEqual(parse("كُتب الدرس")[1].role, "نائب فاعل")
        XCTAssertEqual(parse("كُتِبَتْ الرسالة")[1].role, "نائب فاعل")
        XCTAssertEqual(parse("فُتح الباب")[1].role, "نائب فاعل")
        XCTAssertEqual(parse("يُكْتَبُ الدرس")[1].role, "نائب فاعل")
        let active = parse("كَتب الطالب الدرس", baseline: ["كُتِبَ"])
        XCTAssertEqual(active[1].role, "فاعل")
        XCTAssertEqual(active[2].role, "مفعول به")
        XCTAssertEqual(active[0].root, "كتب")
        let repeated = parse("جاء الطالب ثم رأيت الطالب")
        XCTAssertEqual(repeated[1].governor, 0)
        XCTAssertEqual(repeated[4].governor, 3)
    }

    func testMarkedOrderAndEmptyOrMalformedInputs() {
        XCTAssertTrue(ArabicGrammar.analyze([], baseline: ["زائد"]).isEmpty)
        let source = ["", "ـ", "ر\u{200D}ب", "ق\u{064F}\u{0652}ل", String(repeating: "ت", count: 4097)]
        let result = ArabicGrammar.analyze(source, baseline: ["بديل"])
        XCTAssertEqual(result.map(\.reading), source)
        XCTAssertTrue(result.allSatisfy(\.uncertain))
        let explicit = "الط\u{064E}\u{0651}الِبِ"
        let conflict = parse("جاء " + explicit, baseline: ["جَاءَ", "الطَّالِبُ"])[1]
        XCTAssertTrue(conflict.reading.utf8.elementsEqual(explicit.utf8))
        XCTAssertTrue(conflict.uncertain)
        XCTAssertNotEqual(conflict.sign, "الضمة الظاهرة")
        XCTAssertEqual(parse("في كتَابه", baseline: ["فِي", "مَدْرَسَتُهُ"])[1].reading, "كِتَابِهِ")
    }

    func testLetterSignsAndStructuralNun() {
        let dual = parse("جاء الطالبان")[1]
        XCTAssertEqual(dual.carrier, 6)
        XCTAssertEqual(dual.sign, "الألف")
        XCTAssertEqual(dual.reading, "الطَّالِبَانِ")
        let plural = parse("نجح المهندسون")[1]
        XCTAssertEqual(plural.sign, "الواو")
        XCTAssertEqual(plural.carrier, 7)
        XCTAssertEqual(plural.reading, "الْمُهَنْدِسُونَ")
        let pair = parse("رأيت الطالبَيْنِ")[1]
        XCTAssertEqual(pair.sign, "الياء")
        XCTAssertEqual(pair.reading, "الطَّالِبَيْنِ")
        let either = parse("رأيت الطالبين")[1]
        XCTAssertTrue(either.uncertain)
        XCTAssertEqual(Set([either.reading] + either.alternatives), Set(["الطَّالِبَيْنِ", "الطَّالِبِينَ"]))
        let father = parse("جاء أبو الطالب")[1]
        XCTAssertEqual(father.sign, "الواو")
        XCTAssertEqual(father.carrier, 2)
        XCTAssertEqual(parse("رأيت أخاك")[1].sign, "الألف")
        XCTAssertEqual(parse("مررت بأبيه")[1].sign, "الياء")
    }

    func testCaseIsIndependentOfMarkAndSuffix() {
        let object = parse("رأيت الطالبات")[1]
        XCTAssertEqual(object.state, "منصوب")
        XCTAssertEqual(object.sign, "الكسرة الظاهرة")
        let diptote = parse("في مساجد")[1]
        XCTAssertEqual(diptote.state, "مجرور")
        XCTAssertEqual(diptote.sign, "الفتحة الظاهرة")
        XCTAssertEqual(parse("في المساجد")[1].sign, "الكسرة الظاهرة")
        XCTAssertEqual(parse("في مساجد المدينة")[1].sign, "الكسرة الظاهرة")
        XCTAssertNil(parse("جاء الفتى")[1].carrier)
        XCTAssertEqual(parse("في القاضي")[1].sign, "الكسرة المقدرة")
        XCTAssertEqual(parse("هذا كتابه")[1].reading, "كِتَابُهُ")
        let clitics = parse("وبكتابهم")[0]
        XCTAssertEqual(clitics.reading, "وَبِكِتَابِهِمْ")
        XCTAssertEqual(clitics.carrier, 5)
        XCTAssertEqual(parse("رأيت طالبا")[1].carrier, 3)
        XCTAssertEqual(parse("رأيت طالبا")[1].reading, "طَالِبًا")
    }

    func testMoodAndSpellingConstraints() {
        let linked = parse("لم يكتب الطالب")[1]
        XCTAssertEqual(linked.state, "مجزوم")
        XCTAssertEqual(linked.sign, "السكون")
        XCTAssertEqual(linked.reading, "يَكْتُبِ")
        XCTAssertEqual(parse("لم يكتبْ الطالب")[1].reading, "يَكْتُبْ")
        XCTAssertEqual(parse("لن يكتبوا")[1].sign, "حذف النون")
        XCTAssertNil(parse("لم يكتبا")[1].carrier)
        XCTAssertEqual(parse("هم يكتبون")[1].sign, "ثبوت النون")
        XCTAssertEqual(parse("لم يدع")[1].sign, "حذف حرف العلة")
        XCTAssertEqual(parse("لن يرمي")[1].reading, "يَرْمِيَ")
        XCTAssertTrue(parse("لم يدعو")[1].uncertain)
        XCTAssertTrue(parse("لن يكتبون")[1].uncertain)
        XCTAssertEqual(parse("اكتب الدرس")[1].role, "مفعول به")
    }

    func testClauseStructureAndAttachment() {
        let nested = parse("في باب بيت الطالب")
        XCTAssertEqual(nested.map(\.governor), [nil, 0, 1, 2])
        XCTAssertEqual(nested[3].role, "مضاف إليه")
        let fronted = parse("قرأ الدرسَ الطالبُ")
        XCTAssertEqual(fronted[1].role, "مفعول به")
        XCTAssertEqual(fronted[2].role, "فاعل")
        XCTAssertEqual(parse("الدرسَ قرأ الطالب")[0].governor, 1)
        XCTAssertEqual(parse("الطالب يكتب الدرس")[2].role, "مفعول به")
        XCTAssertEqual(parse("أعطيت الطالب كتابا")[2].role, "مفعول به ثان")
        XCTAssertEqual(parse("ظننت الطالب مجتهدا")[1].role, "مفعول به أول")
        XCTAssertEqual(parse("لا طالب حاضر")[1].role, "اسم لا")
        XCTAssertEqual(parse("يا طالب العلم")[1].role, "منادى")
        XCTAssertEqual(parse("جاء الطالب مسرورا")[2].role, "حال")
        XCTAssertEqual(parse("جاء الطلاب إلا طالبا")[3].role, "مستثنى")
        XCTAssertEqual(parse("جاء الطالب والمعلم")[2].role, "معطوف")
        XCTAssertEqual(parse("هذا الطالب مجتهد")[1].role, "بدل")
        XCTAssertEqual(parse("اشتريت عشرين كتابا")[2].role, "تمييز")
        XCTAssertEqual(parse("إن تجتهد تنجح")[2].governor, 0)
        XCTAssertEqual(parse("الطالب الذي كتب الدرس حاضر")[4].role, "خبر")
    }

    func testAmbiguousReadingsRemainReviewable() {
        for word in ["علم", "كتب"] {
            let item = parse(word)[0]
            XCTAssertTrue(item.uncertain)
            XCTAssertGreaterThanOrEqual(item.alternatives.count, 2)
        }
        XCTAssertTrue(parse("من طلب العلم")[0].uncertain)
        XCTAssertEqual(parse("من طلب العلم نجح")[0].role, "اسم شرط جازم")
        XCTAssertEqual(parse("مِن طلب العلم")[0].role, "حرف جر")
        XCTAssertTrue(parse("كتاب الطالب الجديد")[2].uncertain)
        XCTAssertTrue(parse("زغلطم")[0].uncertain)
    }

    func testVerbalPredicateClosesTheNominalOperator() {
        for (text, subject) in [
            ("إن النجار يصنع الأثاث", "اسم إن"),
            ("كان النجار يصنع الأثاث", "اسم كان"),
            ("أن النجار لم يصنع الأثاث", "اسم أن"),
        ] {
            let d = parse(text)
            XCTAssertEqual(d[1].role, subject, text)
            XCTAssertEqual(d.last?.role, "مفعول به", text)
            XCTAssertEqual(d.last?.governor, d.count - 2, text)
            XCTAssertEqual(d.last?.state, "منصوب", text)
        }
        let attached = parse("إنه يفتح الخزانة")
        XCTAssertEqual(attached[0].cuts, [2])
        XCTAssertEqual(attached[2].role, "مفعول به")
        let passive = parse("إن الصندوق يُفْتَحُ بالمفتاح")
        XCTAssertEqual(passive[2].pos, "فعل مضارع مبني للمجهول")
        XCTAssertEqual(passive[3].state, "مجرور")
    }

    func testParticleScopeAndCoordination() {
        let absent = parse("أن لا تترك الحقيبة")
        XCTAssertEqual(absent[0].reading, "أَنْ")
        XCTAssertEqual(absent[2].state, "منصوب")
        XCTAssertEqual(absent[2].governor, 0)
        let past = parse("أَنْ وصل القطار ثم يرجع المسافر")
        XCTAssertEqual(past[0].role, "حرف مصدري")
        XCTAssertNil(past[4].governor)
        XCTAssertEqual(past[4].state, "مرفوع")
        for (input, mood) in [("لن يخرج ويدخل", "منصوب"), ("لم يخرج أو يدخل", "مجزوم")] {
            let d = parse(input)
            XCTAssertEqual(d.last?.governor, 0, input)
            XCTAssertEqual(d.last?.state, mood, input)
        }
        let changed = parse("لم يخرج ولن يدخل")
        XCTAssertEqual(changed[3].state, "منصوب")
        XCTAssertEqual(changed[3].governor, 2)
        XCTAssertNil(parse("لم يخرج ويدخلُ")[2].governor)
        XCTAssertNil(parse("لن الحارس يخرج")[2].governor)
        XCTAssertEqual(parse("لَمَّا وصل القطار خرج المسافر")[0].role, "ظرف زمان")
        XCTAssertEqual(parse("لَمَّا يصل")[1].state, "مجزوم")
    }

    func testConditionalRequiresRelatedClauses() {
        let condition = parse("إن لم تجتهد تندم")
        XCTAssertEqual(condition[0].role, "حرف شرط جازم")
        XCTAssertEqual(condition[2].governor, 1)
        XCTAssertEqual(condition[3].governor, 0)
        XCTAssertEqual(condition[3].state, "مجزوم")
        for text in ["مَن يزرعْ يحصدْ", "ما تزرعْ تحصدْ"] {
            let d = parse(text)
            XCTAssertEqual(d[0].role, "اسم شرط جازم", text)
            XCTAssertEqual(d[1].governor, 0, text)
            XCTAssertEqual(d[2].governor, 0, text)
            XCTAssertEqual(d[2].state, "مجزوم", text)
        }
        for text in ["من خرج ثم رجع", "من خرج ورجع", "من يخرجُ يرجعُ", "من خرج زغلطم رجع"] {
            let d = parse(text)
            XCTAssertNotEqual(d[0].role, "اسم شرط جازم", text)
            XCTAssertNotEqual(d.last?.state, "مجزوم", text)
        }
        let barrier = parse("إن تجتهد ثم تكتب")
        XCTAssertNil(barrier[3].governor)
        XCTAssertEqual(barrier[3].state, "مرفوع")
        for word in ["إن", "أن", "ما"] {
            XCTAssertTrue(parse(word)[0].uncertain)
        }
    }

    func testMinManAndMaReadingsFollowCaseAndClitics() {
        let source = parse("مِن كُتُب الرحالة")
        XCTAssertEqual(source[0].role, "حرف جر")
        XCTAssertEqual(source[1].reading, "كُتُبِ")
        XCTAssertEqual(source[2].role, "مضاف إليه")
        let whereFrom = parse("من القلعةِ")
        XCTAssertEqual(whereFrom[0].reading, "مِنَ")
        XCTAssertEqual(whereFrom[1].state, "مجرور")
        let who = parse("من الحارسُ")
        XCTAssertEqual(who[0].role, "اسم استفهام")
        XCTAssertEqual(who[0].reading, "مَنِ")
        XCTAssertEqual(who[1].state, "مرفوع")
        for text in ["من أنت", "ما هذا"] {
            XCTAssertEqual(parse(text)[0].role, "اسم استفهام", text)
        }
        let suffixed = parse("ومنه يخرج الماء")
        XCTAssertEqual(suffixed[0].reading, "وَمِنْهُ")
        XCTAssertEqual(suffixed[0].cuts, [1, 3])
        XCTAssertEqual(suffixed[0].role, "حرف جر")
        XCTAssertEqual(suffixed[2].role, "فاعل")
        let open = parse("ومن كتب الرحالة")
        XCTAssertTrue(open[0].uncertain)
        XCTAssertTrue(open[0].alternatives.contains("وَمِنْ"))
        XCTAssertTrue(open[1].alternatives.contains("كُتُبِ"))
        XCTAssertTrue(parse("ما قرأ الرحالة")[0].uncertain)
        let negated = parse("ما خرج إلا الحارس")
        XCTAssertEqual(negated[0].role, "حرف نفي")
        XCTAssertEqual(negated[3].role, "فاعل")
    }

    func testRelativeConsumesItsOuterSlotAndRestoresTheParent() {
        let personal = parse("رأيت من صنع القاربَ")
        XCTAssertEqual(personal[1].role, "اسم موصول")
        XCTAssertEqual(personal[1].governor, 0)
        XCTAssertEqual(personal[1].state, "مبني في محل نصب")
        XCTAssertEqual(personal[3].role, "مفعول به")
        let thing = parse("قرأت ما كتب المحررُ")
        XCTAssertEqual(thing[1].role, "اسم موصول")
        XCTAssertEqual(thing[3].role, "فاعل")
        let linked = parse("مررت بمن رسم اللوحةَ")
        XCTAssertEqual(linked[1].cuts, [1])
        XCTAssertEqual(linked[1].state, "مبني في محل جر")
        XCTAssertEqual(linked[1].reading, "بِمَنْ")
        let d = parse("إن اللوحة التي رسمها الفنانُ جميلة")
        XCTAssertEqual(d[3].cuts, [3])
        XCTAssertEqual(d[4].role, "فاعل")
        XCTAssertEqual(d[4].governor, 3)
        XCTAssertEqual(d[5].role, "خبر إن")
        XCTAssertEqual(d[5].governor, 0)
    }

    func testCaseEvidenceOutweighsOrderAndStructuralVowels() {
        for text in ["شَكَرَ الحارسَ الطَّبِيبُ", "شَكَرَ الحارس المهندسانِ", "شَكَرَ العاملَيْنِ الحارس"] {
            let d = parse(text)
            XCTAssertEqual(d[1].role, "مفعول به", text)
            XCTAssertEqual(d[2].role, "فاعل", text)
            XCTAssertEqual(d[1].governor, 0, text)
            XCTAssertEqual(d[2].governor, 0, text)
        }
        let usual = parse("شَكَرَ المهندسونَ الحارس")
        XCTAssertEqual(usual[1].role, "فاعل")
        XCTAssertEqual(usual[2].role, "مفعول به")
        let ambiguous = parse("شَكَرَ الحارس النجار")
        XCTAssertTrue(ambiguous[1].uncertain)
        XCTAssertTrue(ambiguous[2].uncertain)
        XCTAssertTrue(ambiguous[1].alternatives.contains { $0.hasSuffix("سَ") })
        XCTAssertTrue(ambiguous[2].alternatives.contains { $0.hasSuffix("رُ") })
        let fronted = parse("الحقيبةَ حمل الحارس")
        XCTAssertEqual(fronted[0].role, "مفعول به مقدم")
        XCTAssertEqual(fronted[2].role, "فاعل")
        XCTAssertNotEqual(parse("القلعةَ سقط الحارس")[0].role, "مفعول به مقدم")
        XCTAssertNotEqual(parse("الحقيبةَ حُمِلَتْ")[0].role, "مفعول به مقدم")
    }

    func testVoiceAndValencyRespectTypedEvidence() {
        let active = parse("فتح الحارسُ الخزانةَ", baseline: ["فُتِحَ"])
        XCTAssertEqual(active[0].reading, "فَتَحَ")
        XCTAssertEqual(active[1].role, "فاعل")
        XCTAssertEqual(active[2].role, "مفعول به")
        XCTAssertEqual(parse("فتح الحارس الخزانة", baseline: ["فُتِحَ"])[0].reading, "فَتَحَ")
        XCTAssertFalse(parse("شَكَرَ الحارس")[0].uncertain)
        let competing = parse("شكر الحارس")
        XCTAssertTrue(competing[0].uncertain)
        XCTAssertTrue(competing[0].alternatives.contains("شُكِرَ"))
        let passive = parse("فُتِحَتْ الخزانة", baseline: ["فَتَحْتُ"])
        XCTAssertEqual(passive[1].role, "نائب فاعل")
        XCTAssertTrue(parse("فُتِحَ الخزانةَ")[1].uncertain)
        let unknown = parse("نُقِشَ الرمز")
        XCTAssertEqual(unknown[1].role, "نائب فاعل")
        XCTAssertNil(unknown[0].root)
        let marked = parse("عُلِّمَ المتدرب المهارة")
        XCTAssertEqual(marked[0].pattern, "فُعِّلَ")
        XCTAssertEqual(marked[1].role, "نائب فاعل")
        XCTAssertEqual(marked[2].role, "مفعول به ثان")
        XCTAssertNil(parse("الضيف قائم")[1].root)
        let extra = parse("فُتِحَ البابُ القطار")[2]
        XCTAssertTrue(extra.uncertain)
        XCTAssertFalse(extra.hasResolvedRole)
        XCTAssertEqual(extra.state, "غير محسوم")
        XCTAssertNil(extra.carrier)
    }

    func testUnlistedPredicatesRequireLocalEvidenceAndDoNotInventRoots() {
        for text in ["نَقَشَ الحرفيُّ الرمزَ", "فَحَصَ التقنيُّ المحركَ", "خَبَزَ الطاهي الخبزَ"] {
            let d = parse(text)
            XCTAssertEqual(d[0].pos, "فعل ماض", text)
            XCTAssertNil(d[0].root, text)
            XCTAssertEqual(d[1].role, "فاعل", text)
            XCTAssertEqual(d[2].role, "مفعول به", text)
        }
        let reversed = parse("فَحَصَ المحركَ التقنيُّ")
        XCTAssertEqual(reversed[1].role, "مفعول به")
        XCTAssertEqual(reversed[2].role, "فاعل")
        let governed = parse("لن يَفْحَص التقنيُّ المحركَ")
        XCTAssertEqual(governed[1].reading, "يَفْحَصَ")
        XCTAssertNil(governed[1].root)
        XCTAssertEqual(governed[1].governor, 0)
        let unknownPassive = parse("لم يُنْقَش الرمز")
        XCTAssertEqual(unknownPassive[1].state, "مجزوم")
        XCTAssertEqual(unknownPassive[1].sign, "السكون")
        XCTAssertEqual(unknownPassive[2].role, "نائب فاعل")
        XCTAssertNotEqual(parse("حَجَرَ الجدارِ")[0].pos, "فعل ماض")
        XCTAssertNotEqual(parse("في حَجَرِ الجدار")[1].pos, "فعل ماض")
        XCTAssertTrue(parse("نقش")[0].uncertain)
        XCTAssertNil(parse("غُصْنٌ أخضر")[0].root)
    }

    func testPronounGapAndNominalHomographs() {
        let subject = parse("إنّ كتب الرحالة مفيدة")
        XCTAssertEqual(subject[1].role, "اسم إن")
        XCTAssertEqual(subject[1].reading, "كُتُبَ")
        XCTAssertEqual(subject[2].role, "مضاف إليه")
        XCTAssertEqual(subject[3].role, "خبر إن")
        let prohibitive = parse("لا تفتحْ الخزانة")
        XCTAssertEqual(prohibitive[1].state, "مجزوم")
        XCTAssertEqual(prohibitive[2].role, "مفعول به")
        let unresolved = parse("من البرج")
        XCTAssertTrue(unresolved[0].uncertain)
        XCTAssertTrue(unresolved[1].uncertain)
        XCTAssertTrue(unresolved[1].alternatives.contains { $0.hasSuffix("جُ") })
        XCTAssertEqual(parse("مَنِ السائق")[1].role, "مبتدأ مؤخر")
    }

    func testPrepositionGovernsTheEmbeddedClauseNotItsArguments() {
        let heavy = parse("بأن الحارس حاضر")
        XCTAssertEqual(heavy[0].reading, "بِأَنَّ")
        XCTAssertEqual(heavy[0].cuts, [1])
        XCTAssertEqual(heavy[1].role, "اسم أن")
        XCTAssertEqual(heavy[2].role, "خبر أن")
        let light = parse("بأن يفتح الحارسُ البوابة")
        XCTAssertEqual(light[0].reading, "بِأَنْ")
        XCTAssertEqual(light[1].state, "منصوب")
        XCTAssertEqual(light[2].role, "فاعل")
        XCTAssertEqual(light[3].role, "مفعول به")
        let separated = parse("قبل أن يخرج السائق")
        XCTAssertEqual(separated[0].reading, "قَبْلَ")
        XCTAssertEqual(separated[2].governor, 1)
        XCTAssertEqual(separated[3].role, "فاعل")
        XCTAssertEqual(parse("في أن يجتهد المتدرب")[3].role, "فاعل")
        let question = parse("لمن هذه الحقيبة")
        XCTAssertEqual(question[0].role, "اسم استفهام")
        XCTAssertEqual(question[0].state, "مبني في محل جر")
        XCTAssertEqual(question[0].cuts, [1])
        let books = parse("بِكُتُبِهِ")
        XCTAssertEqual(books[0].cuts, [1, 4])
        XCTAssertEqual(books[0].carrier, 3)
        XCTAssertEqual(books[0].state, "مجرور")
    }

    func testPredicateResumesAfterRelativeAndSharesItsTopic() {
        let outer = parse("الحارس الذي وصل يفتح البوابة")
        XCTAssertEqual(outer[4].role, "مفعول به")
        XCTAssertEqual(outer[4].governor, 3)
        let shared = parse("الرحالة يقرأ ويكتب القصة")
        XCTAssertEqual(shared[3].role, "مفعول به")
        XCTAssertEqual(shared[3].governor, 2)
        let changed = parse("الرحالة يقرأ ويكتب الحارسُ القصة")
        XCTAssertEqual(changed[3].role, "فاعل")
        XCTAssertEqual(changed[4].role, "مفعول به")
        let explicit = parse("شُكِرْتَ")
        XCTAssertEqual(explicit[0].pos, "فعل ماض مبني للمجهول")
        XCTAssertEqual(explicit[0].reading, "شُكِرْتَ")
        XCTAssertFalse(explicit[0].uncertain)
    }

    func testLinkedAnswerAndRestrictionHaveTheirOwnGovernors() {
        let linked = parse("مَن يخرجْ فلن يرجع")
        XCTAssertEqual(linked[0].role, "اسم شرط جازم")
        XCTAssertEqual(linked[1].governor, 0)
        XCTAssertEqual(linked[3].governor, 2)
        XCTAssertEqual(linked[3].state, "منصوب")
        let nominal = parse("من يجتهدْ فهو ناجح")
        XCTAssertEqual(nominal[1].state, "مجزوم")
        XCTAssertEqual(nominal[2].role, "مبتدأ")
        XCTAssertEqual(nominal[3].role, "خبر")
        XCTAssertEqual(nominal[3].governor, 2)
        let question = parse("من الذي حمل الحقيبةَ")
        XCTAssertEqual(question[0].role, "اسم استفهام")
        XCTAssertEqual(question[0].reading, "مَنِ")
        XCTAssertEqual(question[1].role, "اسم موصول")
        XCTAssertEqual(question[3].role, "مفعول به")
        let restricted = parse("ما فتح الحارسُ إلا البوابة")
        XCTAssertEqual(restricted[4].role, "مفعول به")
        XCTAssertEqual(restricted[4].governor, 1)
        let negative = parse("إِنْ هذا إلا قلم")
        XCTAssertEqual(negative[0].role, "حرف نفي")
        XCTAssertEqual(negative[3].role, "خبر")
        XCTAssertEqual(negative[3].state, "مرفوع")
    }

    func testConstructAttachmentUsesAgreementAndPreservesAlternativeCase() {
        let head = parse("باب الحديقة الواسع")
        XCTAssertEqual(head[2].governor, 0)
        XCTAssertEqual(head[2].state, "مرفوع")
        XCTAssertFalse(head[2].uncertain)
        let complement = parse("باب الحديقة الواسعة")
        XCTAssertEqual(complement[2].governor, 1)
        XCTAssertEqual(complement[2].state, "مجرور")
        XCTAssertFalse(complement[2].uncertain)
        let both = parse("باب القصر الواسع")
        XCTAssertTrue(both[2].uncertain)
        XCTAssertTrue(both[2].alternatives.contains { $0.hasSuffix("عُ") })
        let explicit = parse("باب القصر الواسعُ")
        XCTAssertEqual(explicit[2].governor, 0)
        XCTAssertFalse(explicit[2].uncertain)
        XCTAssertTrue(explicit[2].alternatives.isEmpty)
        let conflict = parse("باب الحديقة الواسعةُ")
        XCTAssertTrue(conflict[2].uncertain)
        XCTAssertTrue(conflict[2].reading.hasSuffix("ةُ"))
        XCTAssertNotEqual(parse("كتاب الطالبُ")[1].role, "مضاف إليه")
        XCTAssertEqual(parse("فتح الحارسُ الباب والنافذة")[3].state, "منصوب")
        XCTAssertEqual(parse("فتح الحارسُ الباب والنافذةُ مفتوحة")[3].role, "مبتدأ")
    }
}
