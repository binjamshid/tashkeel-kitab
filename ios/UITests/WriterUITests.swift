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

    func testEnglishSetupAndNotices() {
        let app = launch("en")
        XCTAssertTrue(app.textViews["tashkeel.editor"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["tashkeel.copy"].isEnabled)
        capture("English editor")
        app.buttons["tashkeel.setup"].tap()
        XCTAssertTrue(app.buttons["tashkeel.openSettings"].waitForExistence(timeout: 4))
        capture("English keyboard setup")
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
        app.buttons["tashkeel.setup"].tap()
        let button = app.buttons["tashkeel.openSettings"]
        XCTAssertTrue(button.waitForExistence(timeout: 4))
        XCTAssertTrue(button.label.contains("الإعدادات"))
        capture("Arabic keyboard setup large type")
    }
}
