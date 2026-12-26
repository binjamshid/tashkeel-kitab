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
        chooseKeyboardIfNeeded()
        tap("mode.literal")
    }

    /// UIKit may restore an independent keyboard for each field. Switch only via the system UI.
    private func chooseKeyboardIfNeeded(file: StaticString = #filePath, line: UInt = #line) {
        if key("key.text.643").waitForExistence(timeout: 2) { return }
        let globe = app.buttons["Next keyboard"]
        XCTAssertTrue(globe.waitForExistence(timeout: 3), "The system keyboard switcher is unavailable",
                      file: file, line: line)
        globe.press(forDuration: 0.75)
        let entry = app.cells.matching(NSPredicate(format: "label CONTAINS %@", "Tashkeel Keyboard")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 4), "Enable Tashkeel in Settings before running these cases.",
                      file: file, line: line)
        entry.tap()
        XCTAssertTrue(key("key.text.643").waitForExistence(timeout: 6),
                      "The real keyboard extension did not appear", file: file, line: line)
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
        expect("كتبً", in: paragraph)
        tap("key.layer.numbers")
        capture("Arabic digits")
        typeLetters("١٢٣")
        tap("key.space")
        expect("كتبً١٢٣ ", in: paragraph)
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

    func testConfirmationDoesNotSubmit() {
        app.terminate()
        app.launchArguments += ["-message-field"]
        app.launch()
        let line = app.textFields["fixture.line"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.tap()
        chooseKeyboardIfNeeded()
        tap("mode.full")
        typeLetters("كتب")
        tap("key.confirm")
        expect("كَتَبَ", in: line)
        XCTAssertEqual(app.staticTexts["fixture.submissions"].label, "0")
        tap("key.return")
        let submitted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1"),
                                                 object: app.staticTexts["fixture.submissions"])
        XCTAssertEqual(XCTWaiter.wait(for: [submitted], timeout: 4), .completed)
    }

    func testPasswordFormKeepsTheSecureFieldOnTheSystemKeyboard() {
        app.textFields["fixture.line"].tap()
        capture("Combined form")
        app.secureTextFields["fixture.secure"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(key("key.text.643").exists)
    }

    func testExplicitSelectionAndSplitMarkBoundary() {
        app.buttons["fixture.select"].tap()
        tap("candidate.full")
        expect("· كَتَبَ ·", in: paragraph)
        app.buttons["fixture.split"].tap()
        expect("· بَ ·", in: paragraph)
        XCTAssertFalse(key("candidate.full").exists)
        XCTAssertFalse(key("candidate.internalOnly").exists)
    }

    func testHostSubmissionExcludesPendingWord() {
        tap("mode.full")
        typeLetters("كتب")
        XCTAssertTrue(key("key.confirm").waitForExistence(timeout: 4))
        app.buttons["fixture.send"].tap()
        XCTAssertEqual(app.staticTexts["fixture.submissions"].label, "Sent 0")
        XCTAssertTrue((paragraph.value as? String ?? "").isEmpty)
        paragraph.tap()
        chooseKeyboardIfNeeded()
        tap("mode.full")
        typeLetters("كتب")
        tap("key.space")
        typeLetters("كتب")
        app.buttons["fixture.send"].tap()
        XCTAssertEqual(app.staticTexts["fixture.submissions"].label, "Sent 7")
        expect("كَتَبَ ", in: paragraph)
    }

    func testWriterPreviewUpdatesAfterEditingAndCopy() {
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        chooseKeyboardIfNeeded()
        tap("mode.literal")
        typeLetters("كتب")
        expect("كتب", in: editor)
        let preview = app.staticTexts["tashkeel.preview"]
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "كَتَبَ"), object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 5), .completed)
        app.buttons["tashkeel.dismiss"].tap()
        let copy = app.buttons["tashkeel.copy"]
        XCTAssertTrue(copy.isEnabled)
        copy.tap()
        XCTAssertTrue(copy.label.contains("Copied"))
        capture("Vocalized passage")
        editor.tap()
        chooseKeyboardIfNeeded()
        tap("key.delete")
        expect("كت", in: editor)
        XCTAssertFalse(copy.label.contains("Copied"))
        XCTAssertNotEqual(preview.label, "كَتَبَ")
    }
}
