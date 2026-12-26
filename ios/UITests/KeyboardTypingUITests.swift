import XCTest

/// Requires the installed Tashkeel keyboard to be enabled and selected in Settings.
@MainActor
final class KeyboardTypingUITests: XCTestCase {
    private var app: XCUIApplication!
    private var paragraph: XCUIElement { app.textViews["fixture.paragraph"] }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-keyboard-host", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(paragraph.waitForExistence(timeout: 6))
        paragraph.tap()
        XCTAssertTrue(key("key.text.643").waitForExistence(timeout: 6),
                      "Enable Tashkeel in Settings and choose it with the globe before running these cases.")
        tap("mode.literal")
    }

    private func key(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "keyboard." + id).firstMatch
    }

    private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        let control = key(id)
        XCTAssertTrue(control.waitForExistence(timeout: 3), id, file: file, line: line)
        control.tap()
    }

    private func typeLetters(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        for scalar in text.unicodeScalars {
            tap("key.text." + String(scalar.value, radix: 16), file: file, line: line)
        }
    }

    private func expect(_ text: String, in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "value == %@", text)
        let changed = XCTNSPredicateExpectation(predicate: predicate, object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed, file: file, line: line)
        XCTAssertEqual(Array((field.value as? String ?? "").utf8), Array(text.utf8), file: file, line: line)
    }

    private func capture(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = name
        item.lifetime = .keepAlways
        add(item)
    }

    func testDirectTypingManualMarksAndNumbers() {
        capture("Arabic keyboard")
        typeLetters("كتت")
        tap("key.delete")
        typeLetters("ب")
        expect("كتب", in: paragraph)
        tap("key.marks")
        expect("كتبَ", in: paragraph)
        tap("key.layer.numbers")
        capture("Arabic digits")
        typeLetters("١٢٣")
        tap("key.space")
        expect("كتبَ١٢٣ ", in: paragraph)
        XCTAssertTrue(key("key.text.643").exists)
    }

    func testPendingWordCommitsOnceAndCanBeReviewed() {
        tap("mode.full")
        typeLetters("كتب")
        XCTAssertTrue(key("key.confirm").waitForExistence(timeout: 3))
        XCTAssertTrue((paragraph.value as? String ?? "").isEmpty)
        capture("Live word")
        tap("key.space")
        expect("كَتَبَ ", in: paragraph)
        typeLetters("كتب")
        tap("candidate.literal")
        expect("كَتَبَ كتب", in: paragraph)
        app.buttons["fixture.dismiss"].tap()
        XCTAssertTrue(key("key.text.643").waitForNonExistence(timeout: 4))
        expect("كَتَبَ كتب", in: paragraph)
    }

    func testConfirmationDoesNotSubmitAndSecureFieldUsesSystemKeyboard() {
        let line = app.textFields["fixture.line"]
        line.tap()
        tap("mode.full")
        typeLetters("كتب")
        tap("key.confirm")
        expect("كَتَبَ", in: line)
        XCTAssertEqual(app.staticTexts["fixture.submissions"].label, "0")
        tap("key.return")
        XCTAssertTrue(app.staticTexts["1"].waitForExistence(timeout: 4))
        app.secureTextFields["fixture.secure"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(key("key.text.643").exists)
    }
}
