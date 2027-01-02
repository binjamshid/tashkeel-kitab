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
        chooseKeyboardIfNeeded(in: paragraph)
        tap("mode.literal")
    }

    /// UIKit may restore an independent keyboard for each field. Switch only via the system UI.
    private func chooseKeyboardIfNeeded(
        in field: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let reference = key("key.text.643")
        if reference.waitForExistence(timeout: 3) {
            // Hide Keyboard can leave iPadOS focused with the whole input view minimized.
            // A second tap in the field is the normal way to bring the keyboard back.
            if !reference.isHittable && reference.frame.minY >= app.frame.maxY - 1 {
                field.tap()
            }
            return
        }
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
        if !control.isHittable {
            // The extension's remote controls can exist at the bottom edge while
            // iPadOS is still animating them into the input window.
            let visible = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"),
                                                    object: control)
            XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 6), .completed, id, file: file, line: line)
        }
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
        if key("key.shift.left").exists {
            tap("key.shift.left")
            tap("key.mark.fathatan")
        } else {
            tap("key.marks")
        }
        expect("كتبً", in: paragraph)
        tap(key("key.layer.numbers.left").exists ? "key.layer.numbers.left" : "key.layer.numbers")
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

    func testEndingsReviewUsesAcceptedContextAndNeverRewritesIt() {
        typeLetters("عل")
        if key("key.shift.left").exists { tap("key.shift.left") }
        typeLetters("ى")
        tap("key.space")
        tap("mode.endings")
        typeLetters("الطالب")
        expect("على ", in: paragraph)
        let candidate = key("candidate.endings")
        XCTAssertTrue(candidate.waitForExistence(timeout: 4))
        candidate.press(forDuration: 0.65)
        XCTAssertTrue(key("candidate.preview").waitForExistence(timeout: 4))
        expect("على ", in: paragraph)
        tap("candidate.apply")
        expect("على الطالبِ", in: paragraph)
        XCTAssertTrue(key("key.return").waitForExistence(timeout: 3))
    }

    func testSelectionReviewCanBeDismissedWithoutApplying() {
        app.buttons["fixture.select"].tap()
        let candidate = key("candidate.full")
        XCTAssertTrue(candidate.waitForExistence(timeout: 4))
        candidate.press(forDuration: 0.65)
        XCTAssertTrue(key("candidate.preview").waitForExistence(timeout: 4))
        tap("candidate.close")
        expect("· كتب ·", in: paragraph)
        tap("candidate.literal")
        expect("· كتب ·", in: paragraph)
        XCTAssertFalse(key("candidate.full").exists)
    }

    func testConfirmationDoesNotSubmit() {
        app.terminate()
        app.launchArguments += ["-message-field"]
        app.launch()
        let line = app.textFields["fixture.line"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.tap()
        chooseKeyboardIfNeeded(in: line)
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

    func testSpaceDragMovesMultiplePositionsWithoutTypingAnExtraSpace() {
        typeLetters("كتب")
        tap("key.space")
        typeLetters("كتب")
        expect("كتب كتب", in: paragraph)
        let space = key("key.space").coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        space.press(forDuration: 0.6, thenDragTo: space.withOffset(CGVector(dx: 47, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.15)
        typeLetters("ض")
        let field = paragraph.value as? String ?? ""
        XCTAssertEqual(field.replacingOccurrences(of: "ض", with: ""), "كتب كتب")
        XCTAssertEqual(field.count, 8)
        XCTAssertTrue(field.dropLast(2).contains("ض"), "The cursor must move beyond the first step.")
    }

    func testLayoutSpecificAlternatesAndReturnToArabic() {
        if key("key.shift.left").exists {
            let zay = key("key.text.632")
            let start = zay.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 26)),
                        withVelocity: .fast, thenHoldForDuration: 0.05)
            expect("أ", in: paragraph)
            tap("key.shift.left")
            capture("Tablet shifted Arabic")
            tap("key.mark.fatha")
            typeLetters("ب")
            expect("أَب", in: paragraph)
            tap("key.layer.latin")
            typeLetters("a")
            tap("key.shift.right")
            typeLetters("A")
            expect("أَبaA", in: paragraph)
            tap("key.layer.letters")
            // The lower-left cutout of the tall Return key belongs to the
            // backslash key. At the same x coordinate, the upper row is Return.
            let enter = key("key.return")
            enter.coordinate(withNormalizedOffset: CGVector(dx: 0.125, dy: 0.75)).tap()
            expect("أَبaA\\", in: paragraph)
            enter.coordinate(withNormalizedOffset: CGVector(dx: 0.125, dy: 0.25)).tap()
            expect("أَبaA\\\n", in: paragraph)
            tap("key.dismiss")
            XCTAssertTrue(key("key.text.643").waitForNonExistence(timeout: 4))
        } else {
            let alif = key("key.text.627").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let choice = alif.withOffset(CGVector(dx: -40, dy: -58))
            alif.press(forDuration: 0.65, thenDragTo: choice, withVelocity: .slow, thenHoldForDuration: 0.12)
            expect("أ", in: paragraph)
            typeLetters("ب")
            expect("أب", in: paragraph)
        }
    }

    func testEmojiPagesAndDeletingACombiningMark() {
        tap("key.emoji")
        tap("key.text.1f600")
        tap("key.emoji.next")
        tap("key.text.1f44d")
        tap("key.layer.letters")
        typeLetters("ب")
        if key("key.shift.left").exists {
            tap("key.shift.left")
            tap("key.mark.fathatan")
        } else {
            tap("key.marks")
        }
        expect("😀👍بً", in: paragraph)
        tap("key.delete")
        expect("😀👍ب", in: paragraph)
        XCTAssertFalse(key("feedback").exists)
        tap("key.delete")
        expect("😀👍", in: paragraph)
    }

    func testInternalModeAndCopiedUnicodeInNativeEditor() {
        tap("mode.internalOnly")
        typeLetters("كتب")
        tap("key.confirm")
        expect("كَتَب", in: paragraph)

        // Keep this exchange inside the simulator. Use the standard Paste action
        // after copying our own synthetic input instead of reading the clipboard.
        app.terminate()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let editor = app.textViews["tashkeel.editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 6))
        editor.tap()
        chooseKeyboardIfNeeded(in: editor)
        tap("mode.literal")
        typeLetters("كتب")
        expect("كتب", in: editor)
        let preview = app.staticTexts["tashkeel.preview"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "كَتَبَ"),
                                               object: preview)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        app.buttons["tashkeel.dismiss"].tap()
        let copy = app.buttons["tashkeel.copy"]
        XCTAssertTrue(copy.isEnabled)
        copy.tap()
        XCTAssertTrue(copy.label.contains("Copied"))
        editor.tap()
        editor.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.45)).press(forDuration: 0.85)
        let paste = app.menuItems["Paste"]
        XCTAssertTrue(paste.waitForExistence(timeout: 4))
        paste.tap()
        let appended = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@ OR value == %@", "كتب كَتَبَ", "كتبكَتَبَ"),
            object: editor)
        XCTAssertEqual(XCTWaiter.wait(for: [appended], timeout: 4), .completed)
        XCTAssertTrue((editor.value as? String ?? "").utf8.suffix("كَتَبَ".utf8.count).elementsEqual("كَتَبَ".utf8))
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
        chooseKeyboardIfNeeded(in: paragraph)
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
        chooseKeyboardIfNeeded(in: editor)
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
        chooseKeyboardIfNeeded(in: editor)
        tap("key.delete")
        expect("كت", in: editor)
        XCTAssertFalse(copy.label.contains("Copied"))
        XCTAssertNotEqual(preview.label, "كَتَبَ")
    }
}

extension KeyboardTypingUITests {
    /// Switching input methods is an OS operation. Use the installed English
    /// keyboard for the iPad pinch and return to Tashkeel in the given frame.
    /// Pinching the extension's own view need not resize the system window.
    func testSystemKeyboardTransitionPreservesTextAndRestoresLayout() {
        let letter = key("key.text.643")
        let dismiss = key("key.dismiss")
        let english = app.keyboards.firstMatch
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let fullWidth = letter.frame.width
        XCTAssertTrue(fullWidth > 0 && letter.isHittable)
        if pad { XCTAssertTrue(dismiss.exists) }
        typeLetters("كتب")
        expect("كتب", in: paragraph)

        func chooseEnglish() -> Bool {
            let own = key("key.globe")
            let globe = own.exists && own.isHittable ? own : app.buttons["Next keyboard"].firstMatch
            guard globe.waitForExistence(timeout: 6), globe.isHittable else { return false }
            globe.press(forDuration: 0.8)
            let row = app.cells.matching(NSPredicate(format: "label CONTAINS[c] %@", "English")).firstMatch
            guard row.waitForExistence(timeout: 5), row.isHittable else {
                paragraph.tap()
                return false
            }
            row.tap()
            return english.waitForExistence(timeout: 6) && letter.waitForNonExistence(timeout: 6)
        }

        func fullTablet() -> Bool {
            guard english.waitForExistence(timeout: 6) else { return false }
            if english.frame.width > 550 { return true }
            let more = app.buttons["More"].firstMatch
            if more.waitForExistence(timeout: 2) && more.isHittable {
                more.tap()
                let full = app.buttons["Full"].firstMatch
                if full.waitForExistence(timeout: 4) && full.isHittable { full.tap() }
            } else {
                english.pinch(withScale: 3, velocity: 2)
            }
            let expanded = XCTNSPredicateExpectation(predicate: NSPredicate { _,_ in
                english.exists && english.frame.width > 550
            }, object: english)
            return XCTWaiter.wait(for: [expanded], timeout: 8) == .completed
        }

        func restore() {
            if letter.exists && (!pad || dismiss.exists && letter.frame.width >= fullWidth * 0.85) { return }
            if letter.exists && !chooseEnglish() { return XCTFail("Cannot reach the system keyboard") }
            if pad { XCTAssertTrue(fullTablet(), "The system keyboard did not return to full width") }
            chooseKeyboardIfNeeded(in: paragraph)
        }

        // Keep restoration enabled even if the OS rejects a gesture.
        continueAfterFailure = true
        defer {
            restore()
            XCTAssertTrue(letter.waitForExistence(timeout: 7))
            if pad { XCTAssertTrue(dismiss.waitForExistence(timeout: 6)) }
            XCTAssertGreaterThan(letter.frame.width, fullWidth * 0.85)
        }
        guard chooseEnglish() else { return XCTFail("Enable the English system keyboard for transition tests") }
        if pad {
            guard english.frame.width > 550 else { return XCTFail("The system keyboard was already compact") }
            english.pinch(withScale: 0.24, velocity: -1.7)
            let shrunk = XCTNSPredicateExpectation(predicate: NSPredicate { _,_ in
                english.exists && english.frame.width < 550
            }, object: english)
            guard XCTWaiter.wait(for: [shrunk], timeout: 8) == .completed else {
                return XCTFail("The system keyboard did not float")
            }
        }
        chooseKeyboardIfNeeded(in: paragraph)
        tap("mode.literal")
        if pad {
            XCTAssertLessThan(letter.frame.width, fullWidth * 0.8)
            XCTAssertFalse(dismiss.exists)
        }
        typeLetters("ت")
        expect("كتبت", in: paragraph)
        capture(pad ? "Typed in floating keyboard" : "Typed after keyboard switch")
        restore()
        tap("mode.literal")
        typeLetters("ه")
        expect("كتبته", in: paragraph)
        capture("Restored keyboard with retained text")
    }
}
