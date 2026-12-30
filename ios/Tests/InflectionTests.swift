import Foundation
import XCTest

final class InflectionTests: XCTestCase {
    private func parse(_ sentence: String) -> [ArabicGrammar.Decision] {
        let words = sentence.split(separator: " ").map(String.init)
        let initial = ArabicGrammar.analyze(words, baseline: [])
        let output = ArabicInflection.refine(words, decisions: initial)
        XCTAssertEqual(output.count, words.count)
        for (i, decision) in output.enumerated() {
            XCTAssertTrue(Set(initial[i].cuts).isSubset(of: decision.cuts), sentence)
            XCTAssertEqual(decision.cuts, Set(decision.cuts).sorted())
            XCTAssertTrue(decision.cuts.allSatisfy { (1..<words[i].count).contains($0) })
            XCTAssertEqual(decision.reading.count, words[i].count)
            for (source, result) in zip(words[i], decision.reading) {
                XCTAssertTrue(result.unicodeScalars.starts(with: source.unicodeScalars), sentence)
            }
            XCTAssertFalse(decision.reason.isEmpty)
            XCTAssertFalse(decision.reasonEN.isEmpty)
        }
        return output
    }

    func testFiveNounsAndFirstPersonPossessor() {
        for (text, reading, state, sign, offset) in [
            ("جاء أبوهما", "أَبُوهُمَا", "مرفوع", "الواو", 2),
            ("رأيت أخاكم", "أَخَاكُمْ", "منصوب", "الألف", 2),
            ("مررت بحميها", "بِحَمِيهَا", "مجرور", "الياء", 3),
            ("رأيت فاه", "فَاهُ", "منصوب", "الألف", 1),
            ("مررت بفيه", "بِفِيهِ", "مجرور", "الياء", 2),
            ("في ذي الحجة", "ذِي", "مجرور", "الياء", 1),
        ] {
            let noun = parse(text)[1]
            XCTAssertEqual(noun.reading, reading, text)
            XCTAssertEqual(noun.state, state, text)
            XCTAssertEqual(noun.sign, sign, text)
            XCTAssertEqual(noun.carrier, offset, text)
        }
        let first = parse("جاء أبي")[1]
        XCTAssertEqual(first.reading, "أَبِي")
        XCTAssertEqual(first.sign, "الضمة المقدرة")
        XCTAssertNil(first.carrier)
        XCTAssertEqual(parse("رأيت أخي")[1].sign, "الفتحة المقدرة")
        XCTAssertEqual(parse("مررت بأخي الطالب")[1].sign, "الياء")
    }

    func testWeakFinalsAndSupportAlif() {
        let cases: [(String, String, String, Int?)] = [
            ("جاء محام", "مُحَامٍ", "الضمة المقدرة", nil),
            ("إلى ساع", "سَاعٍ", "الكسرة المقدرة", nil),
            ("جاء الوادي", "الْوَادِي", "الضمة المقدرة", nil),
            ("رأيت الوادي", "الْوَادِيَ", "الفتحة الظاهرة", 5),
            ("رأيت محاميا", "مُحَامِيًا", "الفتحة الظاهرة", 4),
            ("في ناديهم", "نَادِيهِمْ", "الكسرة المقدرة", nil),
            ("رأيت قاضيهم", "قَاضِيَهُمْ", "الفتحة الظاهرة", 3),
            ("جاء فتى", "فَتًى", "الضمة المقدرة", nil),
            ("رأيت عصا", "عَصًا", "الفتحة المقدرة", nil),
            ("في المستشفى", "الْمُسْتَشْفَى", "الكسرة المقدرة", nil),
            ("في مستشفاهم", "مُسْتَشْفَاهُمْ", "الكسرة المقدرة", nil),
        ]
        for (text, reading, sign, carrier) in cases {
            let noun = parse(text)[1]
            XCTAssertEqual(noun.reading, reading, text)
            XCTAssertEqual(noun.sign, sign, text)
            XCTAssertEqual(noun.carrier, carrier, text)
        }
    }

    func testDiptotesWithAndWithoutDefiniteness() {
        for (text, reading, sign) in [
            ("في مصابيح", "مَصَابِيحَ", "الفتحة الظاهرة"),
            ("في المصابيح", "الْمَصَابِيحِ", "الكسرة الظاهرة"),
            ("في مصابيح البيت", "مَصَابِيحِ", "الكسرة الظاهرة"),
            ("مررت بحدائق", "بِحَدَائِقَ", "الفتحة الظاهرة"),
            ("مررت بحدائقهم", "بِحَدَائِقِهِمْ", "الكسرة الظاهرة"),
            ("في تماثيل المدينة", "تَمَاثِيلِ", "الكسرة الظاهرة"),
            ("ذهبت للشوارع", "لِلشَّوَارِعِ", "الكسرة الظاهرة"),
        ] {
            let noun = parse(text)[1]
            XCTAssertEqual(noun.reading, reading, text)
            XCTAssertEqual(noun.state, "مجرور", text)
            XCTAssertEqual(noun.sign, sign, text)
        }
        let construct = parse("في تماثيل المدينة")
        XCTAssertEqual(construct[2].role, "مضاف إليه")
        XCTAssertEqual(construct[2].governor, 1)
        XCTAssertEqual(construct[2].reading, "الْمَدِينَةِ")
    }

    func testLetterCarriersAndDroppedNun() {
        for (text, reading, sign, carrier) in [
            ("جاء معلما المدرسة", "مُعَلِّمَا", "الألف", 4),
            ("حضر مهندسو المدينة", "مُهَنْدِسُو", "الواو", 5),
            ("جاء معلموهم", "مُعَلِّمُوهُمْ", "الواو", 4),
            ("رأيت معلمَيْهما", "مُعَلِّمَيْهِمَا", "الياء", 4),
            ("رأيت مهندسِيهم", "مُهَنْدِسِيهِمْ", "الياء", 5),
            ("في كتابَي الطالب", "كِتَابَيْ", "الياء", 4),
            ("مررت بمهندسِي المدرسة", "بِمُهَنْدِسِي", "الياء", 6),
        ] {
            let noun = parse(text)[1]
            XCTAssertEqual(noun.reading, reading, text)
            XCTAssertEqual(noun.sign, sign, text)
            XCTAssertEqual(noun.carrier, carrier, text)
        }
        let ambiguous = parse("رأيت معلميهم")[1]
        XCTAssertTrue(ambiguous.uncertain)
        XCTAssertEqual(Set([ambiguous.reading] + ambiguous.alternatives), ["مُعَلِّمِيهِمْ", "مُعَلِّمَيْهِمْ"])
        let pair = parse("حضر مهندسو المدينة")
        XCTAssertEqual(pair[2].reading, "الْمَدِينَةِ")
        XCTAssertEqual(pair[2].governor, 1)
        XCTAssertEqual(parse("رأيت معلما")[1].reading, "مُعَلِّمًا")
    }

    func testSubstituteKasraAndSuffixHarmony() {
        let object = parse("رأيت مهندساتهم")[1]
        XCTAssertEqual(object.reading, "مُهَنْدِسَاتِهِمْ")
        XCTAssertEqual(object.state, "منصوب")
        XCTAssertEqual(object.sign, "الكسرة الظاهرة")
        XCTAssertEqual(object.carrier, 6)
        let prefixed = parse("وبمدرستهم")[0]
        XCTAssertEqual(prefixed.reading, "وَبِمَدْرَسَتِهِمْ")
        XCTAssertEqual(prefixed.cuts, [1, 2, 7])
        XCTAssertEqual(prefixed.carrier, 6)
        XCTAssertNil(prefixed.governor)
        XCTAssertEqual(parse("جاءت معلماته")[1].reading, "مُعَلِّمَاتُهُ")
        XCTAssertEqual(parse("رأيت طالبات")[1].reading, "طَالِبَاتٍ")
        XCTAssertEqual(parse("رأيت أصواتهم")[1].reading, "أَصْوَاتَهُمْ")
    }

    func testNoisyPredictionsDoNotMoveTheEndingToThePronoun() {
        let words = ["وبمفاتيحهم", "ثم", "رأيت", "مهندساتهم"]
        let prior = ArabicGrammar.analyze(words, baseline: ["وبمفاتيحَهُمُ", "ثُمَّ", "رَأَيْتُ", "مهندساتُهُمُ"])
        let output = ArabicInflection.refine(words, decisions: prior)
        XCTAssertEqual(output[0].reading, "وَبِمَفَاتِيحِهِمْ")
        XCTAssertEqual(output[0].carrier, 7)
        XCTAssertEqual(output[0].cuts, [1, 2, 8])
        XCTAssertEqual(output[3].reading, "مُهَنْدِسَاتِهِمْ")
        XCTAssertEqual(output[3].governor, 2)
        XCTAssertEqual(output[3].carrier, 6)
        let again = ArabicInflection.refine(words, decisions: output)
        XCTAssertEqual(again.map(\.reading), output.map(\.reading))
        XCTAssertEqual(again.map(\.alternatives), output.map(\.alternatives))
    }

    func testConflictsPreserveLettersAndExplicitMarkOrder() {
        for text in ["جاء أباه", "رأيت أخوه", "في معلمو المدرسة", "جاء قاضيا", "رأيت محام", "في معلمونهم"] {
            let noun = parse(text)[1]
            XCTAssertTrue(noun.uncertain, text)
            XCTAssertTrue(noun.reason.contains("الرسم"), text)
            XCTAssertTrue(noun.reasonEN.contains("spelling"), text)
        }
        let typed = "مُعَلِّمَاتُهُمْ"
        let conflict = parse("رأيت " + typed)[1]
        XCTAssertTrue(conflict.uncertain)
        XCTAssertTrue(conflict.reading.utf8.elementsEqual(typed.utf8))
        XCTAssertEqual(conflict.sign, "غير محسوم")
        XCTAssertEqual(parse("في مدرستكِ")[1].reading, "مَدْرَسَتِكِ")
    }

    func testUnrelatedAndUnsupportedInputsStayUntouched() {
        for text in ["فيه", "فينا", "فيك", "لم يدع", "علم", "ذهب", "جاء الطالبان", "معلمي", "قاضي",
                     "في زغلطم", "رأيت بستانا", "جاء العاملون", "مُدُن", "بابه\u{200D}", "قاضٍُ"] {
            let words = text.split(separator: " ").map(String.init)
            let before = ArabicGrammar.analyze(words, baseline: [])
            let after = ArabicInflection.refine(words, decisions: before)
            XCTAssertEqual(before.map(\.reading), after.map(\.reading), text)
            XCTAssertEqual(before.map(\.role), after.map(\.role), text)
            XCTAssertEqual(before.map(\.reason), after.map(\.reason), text)
            XCTAssertEqual(before.map(\.cuts), after.map(\.cuts), text)
        }
        XCTAssertTrue(ArabicInflection.refine(["الفتى"], decisions: []).isEmpty)
    }
}
