import XCTest

/// Short end-to-end checks for every ready pull request. Full journeys: docs/reviews/uiux.md.
final class SmokeTests: AppTestCase {
    /// The system's own question and pickers are outside the app, so this goes the way around them.
    @MainActor func testWelcomeThenSkip() throws {
        let app = launch("empty", arguments: ["-onboarding"])
        let start = app.buttons[AccessibilityID.onboardingStart]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        XCTAssertTrue(start.isHittable)
        keepScreenshot("welcome")
        try audit(app) { XCTAssertTrue($0.buttons[AccessibilityID.onboardingStart].waitForExistence(timeout: 20)) }
        start.tap()

        let next = app.buttons[AccessibilityID.onboardingContinue]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertTrue(next.isEnabled)
        keepScreenshot("where is your music")
        try audit(app) {
            $0.buttons[AccessibilityID.onboardingStart].tap()
            XCTAssertTrue($0.buttons[AccessibilityID.onboardingContinue].waitForExistence(timeout: 20))
        }
        app.buttons[AccessibilityID.onboardingMusicApp].tap()
        app.buttons[AccessibilityID.onboardingFolder].tap()
        XCTAssertFalse(next.isEnabled, "nothing is chosen")

        app.buttons[AccessibilityID.onboardingSkip].tap()
        XCTAssertTrue(app.staticTexts["No music yet"].waitForExistence(timeout: 20))
    }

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
        let remove = app.buttons[AccessibilityID.removeSong].firstMatch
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
        try audit(app) { openSongs(in: $0) }
    }
}
