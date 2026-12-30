import Foundation
import XCTest

final class ArabicGrammarTests: XCTestCase {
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
}
