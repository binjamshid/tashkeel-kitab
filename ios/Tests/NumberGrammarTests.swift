import XCTest

final class NumberGrammarTests: XCTestCase {
    private func parse(_ sentence: String) -> [ArabicGrammar.Decision] {
        let words = sentence.split(separator: " ").map(String.init)
        let prior = ArabicGrammar.analyze(words, baseline: words.map { $0 + "ِ" })
        let result = ArabicNumbers.refine(words, decisions: prior)
        XCTAssertEqual(result.count, words.count)
        for (i, d) in result.enumerated() {
            let bases = words[i].unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) }
            XCTAssertTrue(d.reading.unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) }.elementsEqual(bases))
            if let carrier = d.carrier { XCTAssertTrue((0..<bases.count).contains(carrier)) }
            if let head = d.governor { XCTAssertTrue(words.indices.contains(head) && head != i) }
            XCTAssertTrue([d.role, d.roleEN, d.sign, d.signEN, d.state, d.stateEN, d.reason, d.reasonEN]
                .allSatisfy { !$0.isEmpty })
        }
        return result
    }

    func testConstructAndPolarityDependOnSingularGender() {
        for (input, number, noun) in [
            ("جاء ثلاثة رجال", "ثَلَاثَةُ", "رِجَالٍ"),
            ("قرأت ثلاثة كتب", "ثَلَاثَةَ", "كُتُبٍ"),
            ("في ثلاث مدارس", "ثَلَاثِ", "مَدَارِسَ"),
            ("جاءت أربع طالبات", "أَرْبَعُ", "طَالِبَاتٍ"),
            ("رأيت خمسة مساجد", "خَمْسَةَ", "مَسَاجِدَ"),
            ("من ست قصص", "سِتِّ", "قِصَصٍ"),
            ("اشتريت سبعة أقلام", "سَبْعَةَ", "أَقْلَامٍ"),
            ("في ثماني ساعات", "ثَمَانِي", "سَاعَاتٍ"),
            ("رأيت تسع سيارات", "تِسْعَ", "سَيَّارَاتٍ"),
            ("في عشرة أيام", "عَشَرَةِ", "أَيَّامٍ"),
            ("بعد خمسة أيام", "خَمْسَةِ", "أَيَّامٍ"),
            ("قرأت عشر صفحات", "عَشْرَ", "صَفَحَاتٍ"),
        ] {
            let r = parse(input)
            XCTAssertEqual(r[1].reading, number, input)
            XCTAssertEqual(r[1].governor, 0, input)
            XCTAssertEqual(r[2].reading, noun, input)
            XCTAssertEqual(r[2].role, "مضاف إليه")
            XCTAssertEqual(r[2].state, "مجرور")
            XCTAssertEqual(r[2].governor, 1)
            XCTAssertFalse(r[1].uncertain || r[2].uncertain, input)
        }
        XCTAssertNil(parse("في ثماني ساعات")[1].carrier)
        XCTAssertEqual(parse("في ثلاث مدارس")[2].sign, "الفتحة الظاهرة")
        let sound = parse("جاء ثلاثة معلمين")[2]
        XCTAssertEqual(sound.reading, "مُعَلِّمِينَ")
        XCTAssertEqual(sound.carrier, 4)
        XCTAssertEqual(sound.sign, "الياء")
    }

    func testCompoundsAndDualFirstPart() {
        for (input, first, second, noun) in [
            ("جاء أحد عشر طالبا", "أَحَدَ", "عَشَرَ", "طَالِبًا"),
            ("رأيت إحدى عشرة طالبة", "إِحْدَى", "عَشْرَةَ", "طَالِبَةً"),
            ("جاء اثنا عشر رجلا", "اِثْنَا", "عَشَرَ", "رَجُلًا"),
            ("في اثنتي عشرة مدرسة", "اِثْنَتَيْ", "عَشْرَةَ", "مَدْرَسَةً"),
            ("قرأت ثلاثة عشر كتابا", "ثَلَاثَةَ", "عَشَرَ", "كِتَابًا"),
            ("من سبع عشرة مدينة", "سَبْعَ", "عَشْرَةَ", "مَدِينَةً"),
            ("رأيت ثماني عشرة سيارة", "ثَمَانِيَ", "عَشْرَةَ", "سَيَّارَةً"),
            ("جاء تسعة عشر معلما", "تِسْعَةَ", "عَشَرَ", "مُعَلِّمًا"),
        ] {
            let r = parse(input)
            XCTAssertEqual(r.dropFirst().map(\.reading), [first, second, noun], input)
            XCTAssertEqual(r[2].governor, 1)
            XCTAssertEqual(r[3].role, "تمييز")
            XCTAssertEqual(r[3].state, "منصوب")
            XCTAssertEqual(r[3].governor, 1)
            XCTAssertFalse(r.dropFirst().contains(where: \.uncertain), input)
        }
        XCTAssertEqual(parse("في أحد عشر يوما")[1].state, "مبني في محل جر")
        XCTAssertEqual(parse("جاء اثنا عشر طالبا")[1].sign, "الألف")
        XCTAssertEqual(parse("رأيت اثني عشر طالبا")[1].sign, "الياء")
        XCTAssertEqual(parse("قرأت ثلاثة عشر كتابا")[3].carrier, 3)
    }

    func testDecadesAndCoordination() {
        let subject = parse("حضر عشرون طالبا")
        XCTAssertEqual(subject[1].reading, "عِشْرُونَ")
        XCTAssertEqual(subject[1].sign, "الواو")
        XCTAssertEqual(subject[1].carrier, 3)
        XCTAssertEqual(subject[2].carrier, 3)
        let object = parse("اشتريت واحدا وعشرين قلما")
        XCTAssertEqual(object.dropFirst().map(\.reading), ["وَاحِدًا", "وَعِشْرِينَ", "قَلَمًا"])
        XCTAssertEqual(object[1].carrier, 3)
        XCTAssertEqual(object[2].cuts, [1])
        XCTAssertEqual(object[2].carrier, 4)
        XCTAssertEqual(object[2].governor, 1)
        XCTAssertEqual(object[2].role, "معطوف")
        XCTAssertEqual(object[2].sign, "الياء")
        XCTAssertEqual(object[3].governor, 2)
        XCTAssertEqual(parse("في ثلاث وثلاثين مدرسة").dropFirst().map(\.reading),
                       ["ثَلَاثٍ", "وَثَلَاثِينَ", "مَدْرَسَةً"])
        XCTAssertEqual(parse("جاء اثنان وأربعون رجلا")[1].reading, "اِثْنَانِ")
        XCTAssertEqual(parse("رأيت ثلاثة وتسعين رجلا")[1].reading, "ثَلَاثَةً")
        XCTAssertEqual(parse("في ستين يوما")[1].reading, "سِتِّينَ")
    }

    func testScaleAndAttachedPreposition() {
        for (input, head, noun) in [
            ("اشتريت مئة كتاب", "مِئَةَ", "كِتَابٍ"),
            ("في مائة يوم", "مِائَةِ", "يَوْمٍ"),
            ("جاء ألف طالب", "أَلْفُ", "طَالِبٍ"),
            ("رأيت مئتي طالب", "مِئَتَيْ", "طَالِبٍ"),
            ("جاء ألفا طالب", "أَلْفَا", "طَالِبٍ"),
            ("مررت بخمسة رجال", "بِخَمْسَةِ", "رِجَالٍ"),
            ("مررت بعشرين طالبا", "بِعِشْرِينَ", "طَالِبًا"),
        ] {
            let r = parse(input)
            XCTAssertEqual(r[1].reading, head, input)
            XCTAssertEqual(r[2].reading, noun, input)
        }
        let prefixed = parse("مررت وبثلاثة طلاب")[1]
        XCTAssertEqual(prefixed.cuts, [1, 2])
        XCTAssertEqual(prefixed.carrier, 6)
        XCTAssertNil(prefixed.governor)
        XCTAssertNil(prefixed.root)
        XCTAssertNil(prefixed.pattern)
    }

    func testLocalGovernmentDoesNotInventAnExternalRole() {
        let isolated = parse("ثلاثة كتب")
        XCTAssertTrue(isolated[0].uncertain)
        XCTAssertNil(isolated[0].governor)
        XCTAssertEqual(Set(isolated[0].alternatives), Set(["ثَلَاثَةُ", "ثَلَاثَةَ", "ثَلَاثَةِ"]))
        XCTAssertEqual(isolated[1].reading, "كُتُبٍ")
        XCTAssertEqual(isolated[1].governor, 0)
        let delayed = parse("في الفصل خمسة طلاب")
        XCTAssertEqual(delayed[2].role, "مبتدأ مؤخر")
        XCTAssertEqual(delayed[2].reading, "خَمْسَةُ")
        XCTAssertEqual(delayed[2].governor, 0)
        let particle = parse("إن ثلاثة طلاب")
        XCTAssertEqual(particle[1].role, "اسم إن")
        XCTAssertEqual(particle[1].reading, "ثَلَاثَةَ")
        XCTAssertTrue(parse("رأيت عشرين سغبلا")[2].uncertain)
        let repeated = parse("جاء ثلاثة طلاب ثم رأيت ثلاثة طلاب")
        XCTAssertEqual(repeated[1].reading, "ثَلَاثَةُ")
        XCTAssertEqual(repeated[5].reading, "ثَلَاثَةَ")
        XCTAssertEqual(repeated[5].governor, 4)
        XCTAssertEqual(repeated[6].governor, 5)
    }

    func testNoPartialCorrectionWhenEvidenceConflicts() {
        for sentence in [
            "رأيت ثلاث رجال", "في ثلاثة مدارس", "اشتريت خمسة كتاب", "جاء أحد عشرة طالبا",
            "جاء اثني عشر طالبا", "في عشرون يوما", "جاء عشرون طلاب", "رأيت عشرين طالب",
            "اشتريت مئة كتب", "في ثلاثةَ كتب", "جاء ثلاثة رجالٌ", "رأيت ثلاثَة عشر كَتابا",
            "في ثلاثة عشْر يوما", "رأيت ثلاثةً كتب", "في ثلاثة كتبَ", "جاء ثلاثة معلمون",
        ] {
            let r = parse(sentence)
            XCTAssertTrue(r.dropFirst().allSatisfy(\.uncertain), sentence)
            XCTAssertEqual(r.dropFirst().map(\.reading), sentence.split(separator: " ").dropFirst().map(String.init))
        }
        let marked = "سِت\u{064E}\u{0651}ةَ"
        XCTAssertTrue(parse("رأيت " + marked + " طلاب")[1].reading.utf8.elementsEqual(marked.utf8))
    }

    func testNoCountInferenceForUnrelatedWordsOrRanges() {
        for sentence in [
            "أحد الطلاب", "ما جاء أحد", "ألف الكاتب كتابا", "أَلَّفَ قصة", "هذا سَبُعٌ",
            "في يوم الأحد", "العدد ثلاثة", "من ثلاثة إلى خمسة كتب", "بين عشرين وثلاثين طالبا",
            "رأيت خمسة", "في خمسة سغبل", "ثلاثة ـ كتب", "قرأت ثلاثة كتب الطالب", "في خُمُس ساعة",
        ] {
            let words = sentence.split(separator: " ").map(String.init)
            let old = ArabicGrammar.analyze(words, baseline: [])
            let new = ArabicNumbers.refine(words, decisions: old)
            XCTAssertEqual(old.map(\.reading), new.map(\.reading), sentence)
            XCTAssertEqual(old.map(\.role), new.map(\.role), sentence)
        }
        XCTAssertTrue(ArabicNumbers.refine(["ثلاثة", "كتب"], decisions: []).isEmpty)
    }
}
