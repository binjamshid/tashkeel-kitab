import XCTest

/// These cases exercise the actual host editor and never install or substitute a keyboard.
@MainActor
final class WriterUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch(_ language: String, size: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(\(language))",
                               "-AppleLocale", language == "ar" ? "ar_OM" : "en_US"]
        if let size { app.launchArguments += ["-UIPreferredContentSizeCategoryName", size] }
        app.launch()
        return app
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }

    private func assertReachableLink(
        _ app: XCUIApplication, id: String, label: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let link = app.descendants(matching: .any).matching(identifier: id).firstMatch
        for _ in 0..<5 where !link.isHittable { app.swipeUp() }
        XCTAssertTrue(link.isHittable, id, file: file, line: line)
        XCTAssertEqual(link.label, label, file: file, line: line)
    }

    func testEnglishSetupAndNotices() {
        let app = launch("en")
        XCTAssertTrue(app.textViews["tashkeel.editor"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["tashkeel.copy"].isEnabled)
        capture("English editor")
        assertReachableLink(app, id: "tashkeel.writing.privacyPolicy", label: "Privacy Policy")
        app.buttons["tashkeel.setup"].tap()
        XCTAssertTrue(app.buttons["tashkeel.openSettings"].waitForExistence(timeout: 4))
        capture("English keyboard setup")
        assertReachableLink(app, id: "tashkeel.setup.privacyPolicy", label: "Privacy Policy")
        assertReachableLink(app, id: "tashkeel.setup.help", label: "Help")
        let software = app.buttons["Software license and notices"]
        for _ in 0..<4 where !software.isHittable { app.swipeUp() }
        XCTAssertTrue(software.isHittable)
        software.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "MIT License"))
            .firstMatch.waitForExistence(timeout: 4))
        app.navigationBars.buttons.firstMatch.tap()
        let ofl = app.buttons["SIL Open Font License 1.1"]
        XCTAssertTrue(ofl.waitForExistence(timeout: 3))
        ofl.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Khaled Hosny"))
            .firstMatch.waitForExistence(timeout: 4))
    }

    func testArabicAndLargeType() {
        let app = launch("ar", size: "UICTContentSizeCategoryAccessibilityM")
        XCTAssertTrue(app.textViews["tashkeel.editor"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["النص الأصلي"].exists)
        capture("Arabic editor large type")
        assertReachableLink(app, id: "tashkeel.writing.privacyPolicy", label: "سياسة الخصوصية")
        app.buttons["tashkeel.setup"].tap()
        let button = app.buttons["tashkeel.openSettings"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        XCTAssertTrue(button.label.contains("الإعدادات"))
        capture("Arabic keyboard setup large type")
        assertReachableLink(app, id: "tashkeel.setup.privacyPolicy", label: "سياسة الخصوصية")
        assertReachableLink(app, id: "tashkeel.setup.help", label: "المساعدة")
    }
}

extension WriterUITests {
    private func checkOfflineTools(_ lang: String) {
        let app = launch(lang)
        let arabic = lang == "ar"
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText("جاء الطالب")
        app.buttons["tashkeel.dismiss"].tap()
        let marked = app.staticTexts["tashkeel.preview"]
        let completed = NSPredicate(format: "label ENDSWITH %@", "بُ")
        let ready = XCTNSPredicateExpectation(predicate: completed, object: marked)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 40), .completed)
        XCTAssertEqual(editor.value as? String, "جاء الطالب")
        func tap(_ id: String) {
            let button = app.buttons[id]
            for _ in 0..<6 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, id)
            button.tap()
        }
        tap("tashkeel.copy")
        XCTAssertEqual(app.buttons["tashkeel.copy"].label, arabic ? "تم النسخ" : "Copied")
        tap("tashkeel.witnesses")
        let rules = app.buttons[arabic ? "حسب القاعدة" : "By rule"]
        XCTAssertTrue(rules.waitForExistence(timeout: 10))
        rules.tap()
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 40))
        capture("Local sources \(lang)")
        app.buttons[arabic ? "تم" : "Done"].tap()
        tap("tashkeel.workshop")
        XCTAssertTrue(app.navigationBars[arabic ? "ورشة الخطوط" : "Font workshop"].waitForExistence(timeout: 10))
        capture("Font workshop \(lang)")
    }

    func testOfflineToolsEnglish() { checkOfflineTools("en") }
    func testOfflineToolsArabic() { checkOfflineTools("ar") }

    private func checkFontConversion(_ language: String) {
        let app = launch(language)
        let arabic = language == "ar"
        func reveal(_ element: XCUIElement, towardTop: Bool = false) {
            for _ in 0..<6 {
                if element.isHittable { return }
                if towardTop { app.swipeDown() } else { app.swipeUp() }
            }
            XCTAssertTrue(element.isHittable, element.identifier)
        }
        func toggle(_ name: String, from initial: String = "0", towardTop: Bool = false) {
            let item = app.switches["workshop." + name].firstMatch
            reveal(item, towardTop: towardTop)
            XCTAssertEqual(item.value as? String, initial)
            // A Form exposes both the full row and, on some runtimes,
            // its switch. The label at the row midpoint is not the control.
            let control = item.descendants(matching: .switch).firstMatch
            if control.exists {
                control.tap()
            } else if item.frame.width > 2 * item.frame.height {
                let edge = min(0.2, 34 / item.frame.width)
                item.coordinate(withNormalizedOffset: CGVector(dx: arabic ? edge : 1-edge, dy: 0.5)).tap()
            } else {
                item.tap()
            }
            let changed = NSPredicate(format: "value == %@", initial == "0" ? "1" : "0")
            let change = XCTNSPredicateExpectation(predicate: changed, object: item)
            XCTAssertEqual(XCTWaiter.wait(for: [change], timeout: 8), .completed, name)
        }
        XCTAssertTrue(app.textViews["tashkeel.editor"].waitForExistence(timeout: 20))
        let workshop = app.buttons["tashkeel.workshop"]
        reveal(workshop)
        workshop.tap()
        let sample = app.buttons["workshop.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 12))
        XCTAssertEqual(sample.label, arabic ? "تجربة خطّ كتاب المرفق" : "Try the included Kitab font")
        sample.tap()
        XCTAssertTrue(app.staticTexts["workshop.family"].waitForExistence(timeout: 25))
        let convert = app.buttons["workshop.convert"]
        XCTAssertFalse(convert.exists)
        toggle("preview")
        toggle("modify")
        reveal(convert)
        XCTAssertTrue(convert.isEnabled)
        toggle("web", towardTop: true)
        XCTAssertTrue(convert.waitForExistence(timeout: 8))
        XCTAssertFalse(convert.isEnabled)
        toggle("embed")
        reveal(convert)
        XCTAssertTrue(convert.isEnabled)
        convert.tap()
        let verified = app.staticTexts["workshop.verified"]
        XCTAssertTrue(verified.waitForExistence(timeout: 60))
        let save = app.buttons["workshop.save"]
        reveal(save)
        XCTAssertTrue(save.isEnabled)
        for ext in [".ttf", ".woff2"] {
            let file = app.staticTexts.containing(NSPredicate(format: "label ENDSWITH %@", ext)).firstMatch
            XCTAssertTrue(file.exists)
        }
        capture("Verified font output " + language)
        toggle("embed", from: "1", towardTop: true)
        reveal(convert)
        XCTAssertFalse(convert.isEnabled)
        XCTAssertFalse(save.exists)
        XCTAssertFalse(verified.exists)
    }

    func testArabicFontConversion() { checkFontConversion("ar") }
    func testEnglishFontConversion() { checkFontConversion("en") }
}

extension WriterUITests {
    /// Exercise the rendered suggestions, not just the disclosure controls.
    private func checkWordReview(_ language: String) {
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText("العلم")
        app.buttons["tashkeel.dismiss"].tap()
        let preview = app.staticTexts["tashkeel.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 30))
        let first = preview.label
        XCTAssertNotEqual(first, "العلم")
        func activate(_ id: String) {
            let control = app.descendants(matching: .any).matching(identifier: id).firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 20), id)
            for _ in 0..<6 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.isHittable, id)
            control.tap()
        }
        activate("analysis.words")
        activate("analysis.word.0")
        let option = app.buttons["analysis.choice.0.0"]
        XCTAssertTrue(option.waitForExistence(timeout: 10))
        let other = option.label
        let meanings = language == "ar" ? ["المعرفة أو التخصص", "الراية"] : ["knowledge or a discipline", "a flag"]
        XCTAssertTrue(meanings.contains { other.contains($0) }, other)
        capture("Reading alternatives " + language)
        activate("analysis.choice.0.0")
        let expected = String(other.unicodeScalars.prefix { (0x0621...0x0652).contains($0.value) })
        XCTAssertFalse(expected.isEmpty)
        XCTAssertNotEqual(expected, first)
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 20), .completed)
        XCTAssertTrue(other.contains(preview.label))
        XCTAssertEqual(editor.value as? String, "العلم")
        let undo = app.buttons["analysis.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 15))
        for _ in 0..<5 where !undo.isHittable { app.swipeDown() }
        XCTAssertTrue(undo.isHittable)
        undo.tap()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", first), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 20), .completed)
        XCTAssertEqual(editor.value as? String, "العلم")
    }

    func testArabicWordReviewAndUndo() { checkWordReview("ar") }
    func testEnglishWordReviewAndUndo() { checkWordReview("en") }
}

extension WriterUITests {
    private func checkExcerptChoice(_ language: String) {
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        let text = "كل نفس ذائقة الموت"
        // Shared opening of 3:185, 21:35 and 29:57 in the bundled numbered text.
        let reading = "كُلُّ نَفْسٍ ذَائِقَةُ الْمَوْتِ"
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(text)
        app.buttons["tashkeel.dismiss"].tap()
        let preview = app.staticTexts["tashkeel.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 35))
        let original = preview.label
        func tap(_ name: String, up: Bool = true) {
            let button = app.buttons[name]
            for _ in 0..<7 where !button.isHittable {
                if up { app.swipeUp() } else { app.swipeDown() }
            }
            XCTAssertTrue(button.isHittable, name)
            button.tap()
        }
        tap("tashkeel.witnesses")
        let match = app.buttons["witness.match.0"]
        XCTAssertTrue(match.waitForExistence(timeout: 35))
        XCTAssertTrue(match.label.contains(language == "ar" ? "إحالات متعدّدة" : "Competing references"), match.label)
        tap("witness.match.0")
        let choice = app.buttons["witness.use.0"]
        XCTAssertTrue(choice.waitForExistence(timeout: 10))
        XCTAssertEqual(choice.label, language == "ar" ? "استخدم الضبط في المعاينة" : "Use reading in preview")
        capture("Review an excerpt " + language)
        tap("witness.use.0")
        let previewed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", reading), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [previewed], timeout: 25), .completed)
        XCTAssertEqual(editor.value as? String, text)
        XCTAssertTrue(app.buttons["analysis.undo"].waitForExistence(timeout: 15))
        tap("analysis.undo", up: false)
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", original), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 20), .completed)
        XCTAssertFalse(app.buttons["analysis.undo"].exists)
        XCTAssertEqual(editor.value as? String, text)
    }

    func testArabicExcerptChoice() { checkExcerptChoice("ar") }
    func testEnglishExcerptChoice() { checkExcerptChoice("en") }
}

extension WriterUITests {
    private func checkMeter(_ language: String) {
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        let text = "سَلَامٌ عَلَيْكُمْ سَلَامٌ عَلَيْكُمْ"
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(text)
        app.buttons["tashkeel.dismiss"].tap()
        let preview = app.staticTexts["tashkeel.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 30))
        let first = preview.label
        for name in ["analysis.words", "analysis.prosody"] {
            let button = app.buttons[name]
            XCTAssertTrue(button.waitForExistence(timeout: 12))
            for _ in 0..<6 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable, name)
            button.tap()
        }
        let matches = app.staticTexts["prosody.matches"]
        XCTAssertTrue(matches.waitForExistence(timeout: 15))
        XCTAssertTrue(matches.label.contains(language == "ar" ? "المتقارب" : "Mutaqārib"), matches.label)
        let foot = app.descendants(matching: .any).matching(identifier:"prosody.foot.Mutaqārib.0").firstMatch
        XCTAssertTrue(foot.waitForExistence(timeout: 10))
        XCTAssertTrue(foot.label.contains("11010"), foot.label)
        capture("Meter and scansion " + language)
        app.buttons[language == "ar" ? "تم" : "Done"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertEqual(preview.label, first)
        XCTAssertEqual(editor.value as? String, text)
    }

    func testArabicMeter() { checkMeter("ar") }
    func testEnglishMeter() { checkMeter("en") }
}

extension WriterUITests {
    private func checkRepeatedWord(_ language: String) {
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        let phrase = "جاء الطالب ثم رأيت الطالب"
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(phrase)
        app.buttons["tashkeel.dismiss"].tap()
        func reach(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 30))
            for _ in 0..<6 where !element.isHittable { app.swipeUp() }
            XCTAssertTrue(element.isHittable)
        }
        let section = app.buttons["analysis.words"]
        reach(section)
        section.tap()
        let find = app.textFields["analysis.find"]
        reach(find)
        find.tap()
        find.typeText("الطالب\n")
        let offsets = [NSString.CompareOptions(), .backwards].map {
            (phrase as NSString).range(of:"الطالب", options:$0).location
        }
        let first = app.buttons["analysis.word.\(offsets[0])"]
        let second = app.buttons["analysis.word.\(offsets[1])"]
        reach(first)
        XCTAssertTrue(first.label.contains("جاء الطالب"), first.label)
        reach(second)
        XCTAssertTrue(second.label.contains("رأيت الطالب"), second.label)
        XCTAssertFalse(app.buttons["analysis.word.0"].exists)
        capture("Repeated word " + language)
        second.tap()
        let clear = app.buttons["analysis.clear"]
        XCTAssertEqual(clear.label, language == "ar" ? "مسح البحث" : "Clear search")
        clear.tap()
        XCTAssertTrue(app.buttons["analysis.word.0"].waitForExistence(timeout: 10))
        XCTAssertEqual(editor.value as? String, phrase)
    }

    func testArabicRepeatedWord() { checkRepeatedWord("ar") }
    func testEnglishRepeatedWord() { checkRepeatedWord("en") }

    private func checkSourceRule(_ language: String) {
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        let text = "إياك نعبد وإياك نستعين"
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(text)
        app.buttons["tashkeel.dismiss"].tap()
        for id in ["analysis.words", "analysis.word.0"] {
            let control = app.buttons[id]
            XCTAssertTrue(control.waitForExistence(timeout: 35))
            for _ in 0..<6 where !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.isHittable, id)
            control.tap()
        }
        let note = app.staticTexts["analysis.sourceRule.0"]
        XCTAssertTrue(note.waitForExistence(timeout: 15))
        XCTAssertEqual(note.label, language == "ar" ? "تقديم ضمير المفعول به" : "A fronted object pronoun")
        for _ in 0..<3 where !note.isHittable { app.swipeUp() }
        XCTAssertTrue(note.isHittable)
        XCTAssertFalse(app.buttons["analysis.choice.0.0"].exists)
        capture("Attributed word locus " + language)
        let role = app.staticTexts["verse.role.0"]
        for _ in 0..<5 {
            if role.exists && role.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(role.isHittable)
        XCTAssertEqual(role.label, language == "ar" ? "مفعول به" : "Direct object")
        capture("Verified verse annotation " + language)
        XCTAssertEqual(editor.value as? String, text)
    }

    func testArabicSourceRule() { checkSourceRule("ar") }
    func testEnglishSourceRule() { checkSourceRule("en") }
}

extension WriterUITests {
    private func checkVerseGrammar(_ language: String) {
        let app = launch(language)
        let arabic = language == "ar"
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        let original = editor.value as? String
        func reveal(_ item: XCUIElement) {
            for _ in 0..<7 {
                if item.exists && item.isHittable { return }
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(item.isHittable, item.identifier)
        }
        let sources = app.buttons["tashkeel.witnesses"]
        reveal(sources)
        sources.tap()
        let byNumber = app.buttons[arabic ? "التحقق برقم السورة والآية" : "Verify by surah and verse"]
        XCTAssertTrue(byNumber.waitForExistence(timeout: 40))
        reveal(byNumber)
        byNumber.tap()
        for key in ["verse.chapter", "verse.number"] {
            let field = app.textFields[key]
            reveal(field)
            field.tap()
            field.typeText("1")
        }
        let dismiss = app.buttons["verse.finish"]
        if dismiss.exists {
            reveal(dismiss)
            dismiss.tap()
        }
        let link = app.buttons["verse.open.1:1"]
        reveal(link)
        link.tap()
        let first = app.buttons["verse.word.0"]
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        reveal(first)
        first.tap()
        let role = app.staticTexts["verse.role.0"]
        reveal(role)
        XCTAssertEqual(role.label, arabic ? "اسم مجرور" : "Object of a preposition")
        let pieces = app.buttons[arabic ? "تفصيل المقاطع والأوجه" : "Segments and additional readings"]
        reveal(pieces)
        pieces.tap()
        let prefix = app.descendants(matching: .any).matching(identifier: "verse.segment.0.0").firstMatch
        reveal(prefix)
        XCTAssertTrue(app.staticTexts[arabic ? "حرف جر" : "Preposition"].firstMatch.exists)
        capture("Numbered source study " + language)
        let bar = app.navigationBars[arabic ? "إعراب الآية في مساق" : "Verse grammar in MASAQ"]
        XCTAssertTrue(bar.waitForExistence(timeout: 8))
        let back = bar.buttons.firstMatch
        XCTAssertTrue(back.isHittable)
        back.tap()
        let close = app.navigationBars[arabic ? "شواهد" : "Textual evidence"].buttons[arabic ? "تم" : "Done"]
        XCTAssertTrue(close.waitForExistence(timeout: 8))
        close.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 10))
        XCTAssertEqual(editor.value as? String, original)
    }

    func testArabicVerseGrammar() { checkVerseGrammar("ar") }
    func testEnglishVerseGrammar() { checkVerseGrammar("en") }
}

extension WriterUITests {
    private func checkGrammaticalExamples(_ language: String) {
        let arabic = language == "ar"
        let app = launch(language)
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        let original = editor.value as? String
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        func reveal(_ item: XCUIElement) {
            for _ in 0..<8 {
                if item.exists && item.isHittable { return }
                app.swipeUp(velocity: .slow)
            }
            XCTAssertTrue(item.isHittable, item.identifier)
        }
        func back(_ name: String) {
            let bar = app.navigationBars[name]
            XCTAssertTrue(bar.waitForExistence(timeout: 15), name)
            let button = bar.buttons.firstMatch
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        let browse = arabic ? "شواهد الإعراب في القرآن" : "Find grammatical examples"
        let results = arabic ? "المواضع المطابقة" : "Matching occurrences"
        let button = app.buttons["tashkeel.witnesses"]
        reveal(button)
        button.tap()
        let open = app.buttons["examples.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 40))
        reveal(open)
        open.tap()
        let input = app.textFields["examples.word"]
        XCTAssertTrue(input.waitForExistence(timeout: 15))
        input.tap()
        input.typeText("الكبرى\n")
        let search = app.buttons["examples.run"]
        reveal(search)
        search.tap()
        XCTAssertTrue(element("examples.total.6").waitForExistence(timeout: 25))
        let first = app.buttons["examples.hit.20:23:4"]
        reveal(first)
        first.tap()
        let selected = app.staticTexts["examples.selected"]
        XCTAssertTrue(selected.waitForExistence(timeout: 15))
        XCTAssertEqual(selected.label, "الْكُبْرَى")
        let warning = app.staticTexts["examples.roleWarning"]
        reveal(warning)
        XCTAssertTrue(warning.label.contains(arabic ? "الوظيفة والحالة" : "role and case"))
        let title = app.staticTexts[arabic ? "توجيهان في مرجع آخر" : "Two readings in another source"]
        reveal(title)
        let reference = app.staticTexts["https://shamela.ws/book/86/1372"]
        reveal(reference)
        capture("Two readings at one position " + language)
        back(arabic ? "موضع الشاهد" : "Example in context")
        back(results)
        let reset = app.buttons["examples.reset"]
        reveal(reset)
        reset.tap()
        let preset = app.buttons["examples.guide.kasra"]
        reveal(preset)
        preset.tap()
        XCTAssertTrue(element("examples.total.555").waitForExistence(timeout: 25))
        XCTAssertTrue(element("examples.parts.560").exists)
        let next = app.buttons["examples.next"]
        reveal(next)
        XCTAssertTrue(app.buttons["examples.hit.2:25:5"].exists)
        capture("Grammatical concordance " + language)
        next.tap()
        XCTAssertTrue(app.buttons["examples.hit.2:148:6"].waitForExistence(timeout: 25))
        let previous = app.buttons["examples.back"]
        reveal(previous)
        previous.tap()
        XCTAssertTrue(app.buttons["examples.hit.2:25:5"].waitForExistence(timeout: 25))
        back(results)
        back(browse)
        let close = app.navigationBars[arabic ? "شواهد" : "Textual evidence"].buttons[arabic ? "تم" : "Done"]
        XCTAssertTrue(close.waitForExistence(timeout: 10))
        close.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        XCTAssertEqual(editor.value as? String, original)
    }

    func testArabicGrammaticalExamples() { checkGrammaticalExamples("ar") }
    func testEnglishGrammaticalExamples() { checkGrammaticalExamples("en") }
}

extension WriterUITests {
    /// Exercise an actual in-flight analysis, a language and size change,
    /// cancellation, suspension and re-entry. The source is synthetic.
    private func lifecycle(_ language: String) {
        let arabic = language == "ar"
        let app = XCUIApplication()
        app.launchArguments = ["-writer-lifecycle", "-AppleLanguages", "(\(language))",
                               "-AppleLocale", arabic ? "ar_OM" : "en_US"]
        app.launch()
        let editor = app.textViews["tashkeel.editor"]
        let stop = app.buttons["tashkeel.stop"]
        let resume = app.buttons["tashkeel.resume"]
        let copy = app.buttons["tashkeel.copy"]
        let change = app.buttons["fixture.writer.switch"]
        let preview = app.staticTexts["tashkeel.preview"]
        let long = String(repeating: "قرأ الطالب الكتاب في المكتبة. ", count: 3_200)
        let short = "استمع الطلاب إلى شرح الأستاذ في القاعة"

        func display(_ target: XCUIElement, above: Bool = false) {
            for _ in 0..<9 {
                if target.exists && target.isHittable { return }
                if above { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(target.isHittable, target.identifier)
        }
        func input(_ name: String) {
            display(editor, above: true)
            editor.tap()
            app.buttons["fixture.writer." + name].tap()
        }
        func same(_ original: String) {
            XCTAssertTrue((editor.value as? String ?? "").utf8.elementsEqual(original.utf8))
        }

        XCTAssertTrue(editor.waitForExistence(timeout: 30))
        let empty = editor.value as? String
        input("long")
        XCTAssertTrue(stop.waitForExistence(timeout: 12))
        XCTAssertFalse(copy.isEnabled)
        change.tap()
        display(stop)
        XCTAssertEqual(stop.label, arabic ? "Stop" : "إيقاف")
        stop.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        XCTAssertEqual(resume.label, arabic ? "Analyze again" : "إعادة التحليل")
        XCTAssertFalse(copy.isEnabled)
        same(long)
        capture("Stopped preview after language and size change " + language)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        let start = ProcessInfo.processInfo.systemUptime
        app.activate()
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        same(long)
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        print("Foreground restore and accessibility verification in \(elapsed) seconds")
        XCTAssertLessThan(elapsed, 10, "Restoring the long editor blocked foreground interaction")
        change.tap()
        display(resume)
        resume.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 12))
        input("short")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: copy)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 50), .completed)
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        same(short)
        let visible = preview.label
        let unmarked = String(visible.unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) && $0 != "ٰ" })
        XCTAssertTrue(unmarked.utf8.elementsEqual(short.utf8))
        XCTAssertNotEqual(visible, short)
        let output = XCTAttachment(data: Data(visible.utf8), uniformTypeIdentifier: "public.utf8-plain-text")
        output.name = "Writer preview " + language
        output.lifetime = .keepAlways
        add(output)
        display(copy)
        capture("Resumed editor " + language)
        copy.tap()
        input("paste")
        same(visible)
        app.terminate()
        app.launch()
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        XCTAssertEqual(editor.value as? String, empty)
        XCTAssertFalse(copy.isEnabled)
    }

    func testArabicWriterLifecycle() { lifecycle("ar") }
    func testEnglishWriterLifecycle() { lifecycle("en") }
}

extension WriterUITests {
    /// A change in one case ending can reverse the two participants. Check
    /// the explanation that is actually presented, not just the preview.
    private func checkArguments(_ language: String) {
        let app = launch(language)
        let ar = language == "ar"
        let editor = app.textViews["tashkeel.editor"]
        let original = "أكرم الضيف الرجل إكراما"
        let guest = (original as NSString).range(of: "الضيف").location
        let man = (original as NSString).range(of: "الرجل").location
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(original)
        app.buttons["tashkeel.dismiss"].tap()

        func reveal(_ item: XCUIElement, above: Bool = false) {
            XCTAssertTrue(item.waitForExistence(timeout: 30), item.identifier)
            for _ in 0..<8 {
                if item.isHittable { return }
                if above { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(item.isHittable, item.identifier)
        }
        func expectPreview(_ text: String) {
            let preview = app.staticTexts["tashkeel.preview"]
            let exact = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: preview)
            XCTAssertEqual(XCTWaiter.wait(for: [exact], timeout: 45), .completed)
            XCTAssertEqual(editor.value as? String, original)
        }
        func detail(_ name: String, at position: Int) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "analysis." + name + ".\(position)").firstMatch
        }
        func inspect(_ position: Int, subject: Bool) {
            let role = detail("role", at: position)
            if !role.exists {
                let row = app.buttons["analysis.word.\(position)"]
                if !row.exists {
                    let section = app.buttons["analysis.words"]
                    reveal(section)
                    section.tap()
                }
                reveal(row)
                row.tap()
            }
            let values = [
                ("role", subject ? (ar ? "فاعل" : "Subject") : (ar ? "مفعول به" : "Direct object")),
                ("state", subject ? (ar ? "مرفوع" : "Nominative") : (ar ? "منصوب" : "Accusative")),
                ("sign", subject ? (ar ? "الضمة" : "ḍamma") : (ar ? "الفتحة" : "fatḥa")),
                ("governor", "أَكْرَمَ")
            ]
            for (id, expected) in values {
                let field = detail(id, at: position)
                reveal(field)
                XCTAssertTrue((field.label + " " + (field.value as? String ?? "")).contains(expected), id + " " + field.label)
            }
        }
        let first = "أَكْرَمَ الضَّيْفُ الرَّجُلَ إِكْرَامًا"
        expectPreview(first)
        inspect(guest, subject: true)
        let other = app.buttons["analysis.choice.\(guest).0"]
        reveal(other)
        XCTAssertTrue(other.label.contains("الضَّيْفَ"))
        other.tap()
        expectPreview("أَكْرَمَ الضَّيْفَ الرَّجُلُ إِكْرَامًا")
        inspect(guest, subject: false)
        capture("Changed subject and object " + language)
        inspect(man, subject: true)
        let undo = app.buttons["analysis.undo"]
        reveal(undo, above: true)
        undo.tap()
        expectPreview(first)
    }

    func testArabicGovernorsAndArguments() { checkArguments("ar") }
    func testEnglishGovernorsAndArguments() { checkArguments("en") }
}

extension WriterUITests {
    private func checkOriginalSukun(_ language: String) {
        let arabic = language == "ar"
        let app = launch(language)
        let text = "لم يكتب الطالب، مِنَ البيتِ"
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 20))
        editor.tap()
        editor.typeText(text)
        app.buttons["tashkeel.dismiss"].tap()
        let preview = app.staticTexts["tashkeel.preview"]
        let item = app.switches["tashkeel.sukun"].firstMatch
        func toggle(_ value: String) {
            XCTAssertTrue(item.waitForExistence(timeout: 35))
            for _ in 0..<5 where !item.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertEqual(item.value as? String, value)
            let control = item.descendants(matching: .switch).firstMatch
            if control.exists {
                control.tap()
            } else if item.frame.width > 2 * item.frame.height {
                let edge = min(0.2, 34 / item.frame.width)
                item.coordinate(withNormalizedOffset: CGVector(dx: arabic ? edge : 1-edge, dy: 0.5)).tap()
            } else { item.tap() }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 35))
        let connected = preview.label
        XCTAssertTrue(connected.contains("يَكْتُبِ"), connected)
        XCTAssertTrue(connected.contains("مِنَ"), connected)
        toggle("0")
        let underlying = connected.replacingOccurrences(of: "يَكْتُبِ", with: "يَكْتُبْ")
        let switched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", underlying), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [switched], timeout: 25), .completed)
        XCTAssertEqual(editor.value as? String, text)
        XCTAssertTrue(app.buttons["tashkeel.copy"].isEnabled)
        capture("Underlying sukun with typed marks " + language)
        toggle("1")
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", connected), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 25), .completed)
        XCTAssertEqual(editor.value as? String, text)
    }

    func testArabicOriginalSukun() { checkOriginalSukun("ar") }
    func testEnglishOriginalSukun() { checkOriginalSukun("en") }
}
