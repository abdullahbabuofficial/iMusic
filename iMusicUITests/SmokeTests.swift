import XCTest

/// Short end-to-end checks for every ready pull request. Full journeys: docs/reviews/uiux.md.
final class SmokeTests: AppTestCase {
    @MainActor func testFirstLaunchShowsWhatToDo() {
        let app = launch("empty")
        XCTAssertTrue(app.staticTexts["No music yet"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons[AccessibilityID.addFiles].isHittable)
        XCTAssertTrue(app.buttons[AccessibilityID.linkFolder].isHittable)
        keepScreenshot("empty library")
    }

    @MainActor func testScanFillsTheLibrary() {
        let app = launch()
        openSongs(in: app)
        let first = row("aac", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: 40))
        XCTAssertTrue(first.label.contains("AAC"), first.label)
        keepScreenshot("songs")
        let song = scrollToRow("a02", in: app)
        XCTAssertTrue(song.exists)
        XCTAssertTrue(song.label.contains("Second Light"), song.label)
        XCTAssertTrue(song.label.contains("Lossless"), song.label)
    }

    @MainActor func testRemoveAndUndo() {
        let app = launch()
        openSongs(in: app)
        let song = row("aac", in: app)
        XCTAssertTrue(song.waitForExistence(timeout: 40))
        song.swipeLeft()
        let remove = app.buttons["Remove"].firstMatch
        if !remove.waitForExistence(timeout: 10) { song.swipeLeft() } // a slow Mac can miss the first swipe
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        let undo = app.buttons[AccessibilityID.undoButton]
        XCTAssertTrue(undo.waitForExistence(timeout: 15))
        XCTAssertTrue(song.waitForNonExistence(timeout: 15))
        undo.tap()
        XCTAssertTrue(song.waitForExistence(timeout: 10))
    }

    @MainActor func testAccessibilityAudit() throws {
        let app = launch()
        openSongs(in: app)
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 40))
        try app.performAccessibilityAudit { issue in
            // Names the element in the log. Returning false keeps it a failure.
            print("AUDIT: error: \(issue.compactDescription) | \(issue.detailedDescription) | \(issue.element?.debugDescription.prefix(400) ?? "no element")")
            return false
        }
    }
}
