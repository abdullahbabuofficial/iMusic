import XCTest

/// Starts the app with its own test songs, and knows how to find things in it.
class AppTestCase: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    @MainActor func launch(_ library: String = "standard", arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTest"] + arguments
        app.launchEnvironment = ["LIBRARY": library]
        app.launch()
        return app
    }

    @MainActor func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor func row(_ fileName: String, in app: XCUIApplication) -> XCUIElement {
        element(AccessibilityID.songRow(fileName), in: app)
    }

    /// Rows outside the screen do not exist for a UI test, so scroll to them.
    @MainActor func scrollToRow(_ fileName: String, in app: XCUIApplication) -> XCUIElement {
        let song = row(fileName, in: app)
        for _ in 0..<8 where !(song.exists && song.isHittable) { app.swipeUp() }
        return song
    }

    /// The tab bar on iPhone, the bar at the top or the sidebar on iPad.
    @MainActor func openTab(_ name: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[name].firstMatch
        let button = tab.waitForExistence(timeout: 10) ? tab : app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), "no tab \(name)")
        button.tap()
    }

    @MainActor func openLibrary(_ part: String, in app: XCUIApplication) {
        openTab("Library", in: app)
        let line = element(AccessibilityID.library(part), in: app)
        XCTAssertTrue(line.waitForExistence(timeout: 60), "no line \(part)")
        line.tap()
    }

    @MainActor func openSongs(in app: XCUIApplication) {
        openLibrary("songs", in: app)
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 60))
    }

    /// Saved with the results of every run, so a person can look at the real screens.
    @MainActor func keepScreenshot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
