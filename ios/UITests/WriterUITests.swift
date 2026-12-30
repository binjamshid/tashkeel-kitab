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
}
