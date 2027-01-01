import XCTest

/// Short end-to-end checks for every ready pull request. Full journeys: docs/reviews/uiux.md.
final class SmokeTests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor private func launch(_ library: String = "standard", arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTest"] + arguments
        app.launchEnvironment = ["LIBRARY": library]
        app.launch()
        return app
    }

    @MainActor private func row(_ fileName: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.songRow(fileName)].firstMatch
    }

    @MainActor func testFirstLaunchShowsWhatToDo() {
        let app = launch("empty")
        XCTAssertTrue(app.staticTexts["No music yet"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons[AccessibilityID.addFiles].isHittable)
        XCTAssertTrue(app.buttons[AccessibilityID.linkFolder].isHittable)
    }

    /// Rows outside the screen do not exist for a UI test, so scroll to them.
    @MainActor private func scrollToRow(_ fileName: String, in app: XCUIApplication) -> XCUIElement {
        let song = row(fileName, in: app)
        for _ in 0..<6 where !song.exists { app.swipeUp() }
        return song
    }

    @MainActor func testScanFillsTheLibrary() {
        let app = launch()
        let first = row("aac", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 40))
        XCTAssertTrue(first.label.contains("AAC"), first.label)
        let song = scrollToRow("a02", in: app)
        XCTAssertTrue(song.exists)
        XCTAssertTrue(song.label.contains("Second Light"), song.label)
        XCTAssertTrue(song.label.contains("Lossless"), song.label)
    }

    @MainActor func testRemoveAndUndo() {
        let app = launch()
        let song = row("aac", in: app)
        XCTAssertTrue(song.waitForExistence(timeout: 40))
        song.swipeLeft()
        app.buttons["Remove"].firstMatch.tap()
        let undo = app.buttons[AccessibilityID.undoButton]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        XCTAssertTrue(song.waitForNonExistence(timeout: 4))
        undo.tap()
        XCTAssertTrue(song.waitForExistence(timeout: 10))
    }

    @MainActor func testAccessibilityAudit() throws {
        let app = launch()
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 40))
        try app.performAccessibilityAudit()
    }
}
