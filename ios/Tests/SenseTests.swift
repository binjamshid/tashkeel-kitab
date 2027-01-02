import Foundation
import XCTest

final class SenseTests: XCTestCase {
    typealias Decision = ArabicGrammar.Decision

    private func parse(_ text: String, baseline: [String] = []) -> [Decision] {
        let words = text.split(separator: " ").map(String.init)
        let input = ArabicGrammar.analyze(words, baseline: baseline)
        let output = ArabicSenses.refine(words, decisions: input)
        XCTAssertEqual(output.count, input.count)
        let marks = Set("ًٌٍَُِّْ".unicodeScalars)
        for (i, d) in output.enumerated() {
            if let head = d.governor { XCTAssertTrue(words.indices.contains(head) && head != i, text) }
            if let carrier = d.carrier { XCTAssertTrue((0..<words[i].count).contains(carrier), text) }
            XCTAssertFalse(d.reason.isEmpty || d.reasonEN.isEmpty)
            for reading in [d.reading] + d.alternatives {
                XCTAssertEqual(
                    words[i].unicodeScalars.filter { !marks.contains($0) },
                    reading.unicodeScalars.filter { !marks.contains($0) }, text)
                var rest = reading.unicodeScalars[...]
                for scalar in words[i].unicodeScalars {
                    guard let j = rest.firstIndex(of: scalar) else {
                        XCTFail("Lost a supplied scalar in \(text) → \(reading)")
                        break
                    }
                    rest = rest[rest.index(after: j)...]
                }
            }
        }
        return output
    }

    private func check(
        _ sentence: String, _ index: Int, _ stem: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let d = parse(sentence)[index]
        let text = d.reading.unicodeScalars
        let wanted = stem.unicodeScalars
        XCTAssertTrue(
            text.indices.contains { text[$0...].starts(with: wanted) },
            "\(sentence) → \(d.reading)", file: file, line: line)
    }

    func testGlossReadsTheDisplayedStemIndependentlyOfPrefixAndEnding() throws {
        let parsed = try XCTUnwrap(parse("نشر المعلم العلم").last)
        XCTAssertEqual(parsed.cuts, [2])
        for spelling in ["الْعِلْمَ", "اَلْعِلْمَ", "العِلْمُ", "الْعِلْمِ"] {
            XCTAssertEqual(ArabicSenses.gloss(spelling, decision: parsed)?.ar, "المعرفة أو التخصص", spelling)
        }
        XCTAssertEqual(ArabicSenses.gloss("اَلْعَلَمَ", decision: parsed)?.ar, "الراية")
        for incomplete in ["اَلْعلمَ", "العِلم", "اَلْعِلَمَ", "العِلْمَُ", "العِلماء"] {
            XCTAssertNil(ArabicSenses.gloss(incomplete, decision: parsed), incomplete)
        }
        let bound = try XCTUnwrap(parse("في علمه").last)
        XCTAssertEqual(ArabicSenses.gloss("عِلْمُهُ", decision: bound)?.en, "knowledge or a discipline")
        XCTAssertEqual(ArabicSenses.gloss("عَلَمِهِ", decision: bound)?.en, "a flag")
    }

    func testKnowledgeAndBannerWithDifferentArgumentsAndWordOrder() {
        check("رفع الطالب العلم", 2, "عَلَم")
        check("طلب الطالب العلم", 2, "عِلْم")
        check("يرفع الحارس العلم", 2, "عَلَم")
        check("يدرس الباحث العلم", 2, "عِلْم")
        check("رفرف العلم", 1, "عَلَم")
        check("العلم يرفرف", 0, "عَلَم")
        check("في علم الأحياء", 1, "عِلْم")
        check("على علم الدولة", 1, "عَلَم")
        let repeated = parse("رفع الطالب العلم ثم طلب المعلم العلم")
        XCTAssertEqual(repeated[2].reading, "الْعَلَمَ")
        XCTAssertEqual(repeated[2].pattern, "فَعَل")
        XCTAssertEqual(repeated[2].governor, 0)
        XCTAssertEqual(repeated[6].reading, "الْعِلْمَ")
        XCTAssertEqual(repeated[6].governor, 4)
    }

    func testPerfectVoiceAndConstructAreDifferentFrames() {
        let active = parse("علم المدير الخبر")
        XCTAssertEqual(active[0].reading, "عَلِمَ")
        XCTAssertEqual(active[1].role, "فاعل")
        XCTAssertEqual(active[2].role, "مفعول به")
        let passive = parse("علم الخبرُ")
        XCTAssertEqual(passive[0].reading, "عُلِمَ")
        XCTAssertEqual(passive[1].role, "نائب فاعل")
        XCTAssertEqual(passive[1].governor, 0)
        XCTAssertEqual(parse("كتب المحرر المقال")[0].reading, "كَتَبَ")
        XCTAssertEqual(parse("كُتِبَ الدرس")[1].role, "نائب فاعل")
        XCTAssertEqual(parse("شعر الطبيب بالتعب")[1].governor, 0)
        let books = parse("قرأت كتب التاريخ")
        XCTAssertEqual(books[1].reading, "كُتُبَ")
        XCTAssertEqual(books[1].governor, 0)
        XCTAssertEqual(books[2].role, "مضاف إليه")
        XCTAssertEqual(books[2].governor, 1)
        XCTAssertEqual(books[2].reading.last, "خِ")
        check("هذه كتب نافعة", 1, "كُتُب")
        check("في كتب العلوم", 1, "كُتُب")
    }

    func testSemanticSubstitutions() {
        for (text, i, expected) in [
            ("توج المجلس الملك", 2, "مَلِك"), ("ورث الأمير الملك", 2, "مُلْك"),
            ("ملك الموت", 0, "مَلَك"), ("الملك العادل", 0, "مَلِك"),
            ("تمشيط الشعر", 1, "شَّعْر"), ("إلقاء الشعر", 1, "شِّعْر"),
            ("غسل الطفل الشعر", 2, "شَّعْر"), ("نظم الشاعر الشعر", 2, "شِّعْر"),
            ("شعر الرأس", 0, "شَعْر"), ("شعر الطفل بالخوف", 0, "شَعَرَ"),
            ("بر الوالدين", 0, "بِرّ"), ("طحن البر", 1, "بُرّ"), ("البر والبحر", 0, "بَرّ"),
            ("فسخ العقد", 1, "عَقْد"), ("ارتدت العقد", 1, "عِقْد"),
            ("فك العقد المتشابكة", 1, "عُقَد"), ("عقد المدير اجتماعا", 0, "عَقَدَ"),
            ("سداد الدين", 1, "دَّيْن"), ("تعاليم الدين", 1, "دِّين"),
        ] { check(text, i, expected) }
    }

    func testInflectionAndCliticBoundariesSurvive() {
        let d = parse("وبالعلم الوطني")[0]
        XCTAssertEqual(d.reading, "وَبِالْعَلَمِ")
        XCTAssertEqual(d.carrier, 6)
        XCTAssertEqual(d.cuts, [1, 2, 4])
        XCTAssertEqual(d.state, "مجرور")
        let suffix = parse("في علمه بالنحو")[1]
        XCTAssertEqual(suffix.reading, "عِلْمِهِ")
        XCTAssertEqual(suffix.carrier, 2)
        XCTAssertEqual(suffix.cuts, [3])
        XCTAssertEqual(suffix.governor, 0)
        let contracted = parse("للشعر المجعد")[0]
        XCTAssertEqual(contracted.reading, "لِلشَّعْرِ")
        XCTAssertEqual(contracted.cuts, [1, 2])
    }

    func testWeakConflictingAndIncompatibleEvidence() {
        for word in ["علم", "كتب", "ملك", "شعر", "بر", "عقد", "العلم", "الشعر"] {
            let d = parse(word)[0]
            XCTAssertTrue(d.uncertain, word)
            XCTAssertFalse(d.alternatives.isEmpty, word)
        }
        for sentence in ["علم الطالب", "كتب الطالب", "رفع العلم الطبي", "قرأت الشعر المجعد"] {
            let i = sentence.hasPrefix("رفع") || sentence.hasPrefix("قرأت") ? 1 : 0
            let d = parse(sentence)[i]
            XCTAssertTrue(d.uncertain, sentence)
            XCTAssertFalse(d.alternatives.isEmpty, sentence)
        }
        let typed = parse("رفع الطالب العِلْمَ")[2]
        XCTAssertEqual(typed.reading, "الْعِلْمَ")
        XCTAssertTrue(typed.uncertain)
        XCTAssertTrue(typed.alternatives.isEmpty)
        XCTAssertEqual(parse("علّم المعلم الطالب الحساب")[0].reading, "عَلَّمَ")
        let ordered = parse("تمشيط الشَّعر")[1]
        XCTAssertTrue(ordered.reading.utf8.starts(with: "الشَّ".utf8))
        let wrongBaseline = parse("تمشيط الشعر", baseline: ["تمشيط", "الشِّعْرِ"])
        XCTAssertTrue(wrongBaseline[1].reading.contains("شَّ"))
    }

    func testBarriersUnsupportedFormsAndMalformedInput() {
        XCTAssertTrue(ArabicSenses.refine([], decisions: []).isEmpty)
        let original = ArabicGrammar.analyze(["رفع", "العلم"], baseline: [])
        XCTAssertEqual(ArabicSenses.refine(["رفع"], decisions: original).map(\.reading), original.map(\.reading))
        for barrier in ["،", ".", "؟", "\n", "x", "مجهول", ""] {
            let words = ["رفع", barrier, "العلم"]
            let d = ArabicSenses.refine(words, decisions: ArabicGrammar.analyze(words, baseline: []))[2]
            XCTAssertTrue(d.uncertain)
            XCTAssertNotEqual(d.pattern, "فَعَل")
        }
        for w in ["عالَم", "أعلام", "معلم", "كتبيات", "مَلَكَة", "شـعر", "شَُعر", "علم،", ""] {
            let words = ["رفع", w]
            let raw = ArabicGrammar.analyze(words, baseline: [])
            let got = ArabicSenses.refine(words, decisions: raw)
            XCTAssertEqual(got.map(\.reading), raw.map(\.reading))
            XCTAssertEqual(got.map(\.reason), raw.map(\.reason))
        }
        for suffix in ["كتبها", "كتبهم", "علمها"] {
            let raw = ArabicGrammar.analyze([suffix], baseline: [])
            XCTAssertEqual(ArabicSenses.refine([suffix], decisions: raw)[0].reading, raw[0].reading)
        }
        var bad = original
        bad[1].governor = Int.max
        bad[1].carrier = -1
        XCTAssertEqual(ArabicSenses.refine(["رفع", "العلم"], decisions: bad)[1].reading, bad[1].reading)
    }
}
