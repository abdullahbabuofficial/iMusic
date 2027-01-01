import XCTest

/// What a person does with the app, from start to end. The list of journeys: docs/reviews/uiux.md.
final class JourneyTests: AppTestCase {
    @MainActor func testPlayASongAndUseThePlayer() {
        let app = launch()
        openSongs(in: app)
        row("aac", in: app).tap()

        let bar = element(AccessibilityID.miniPlayer, in: app)
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        keepScreenshot("songs with mini player")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Now playing'")).firstMatch.tap()

        let title = element(AccessibilityID.playerTitle, in: app)
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertEqual(title.label, "Compressed")
        keepScreenshot("player")

        app.buttons["Next song"].firstMatch.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "First Light", timeout: 10), "now \(title.label)")

        element(AccessibilityID.playerQueue, in: app).tap()
        XCTAssertTrue(app.staticTexts["Up Next"].waitForExistence(timeout: 10))
        keepScreenshot("up next")
        element(AccessibilityID.playerLyrics, in: app).tap()
        XCTAssertTrue(app.staticTexts["No lyrics in this file"].waitForExistence(timeout: 10))

        element(AccessibilityID.playerClose, in: app).tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 10))
        XCTAssertTrue(bar.isHittable)
        XCTAssertTrue(row("aac", in: app).exists, "the list must be where it was")
    }

    @MainActor func testSearch() {
        let app = launch()
        openSongs(in: app) // the songs are there
        openTab("Search", in: app)
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        field.typeText("second")
        XCTAssertTrue(row("a02", in: app).waitForExistence(timeout: 20))
        keepScreenshot("search")
    }

    @MainActor func testMakeAPlaylist() {
        let app = launch()
        openSongs(in: app)
        row("aac", in: app).press(forDuration: 1.2)
        app.buttons["Add to Playlist…"].firstMatch.tap()
        app.buttons["New Playlist"].firstMatch.tap()
        let name = app.textFields[AccessibilityID.newPlaylistName]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Evening")
        app.buttons[AccessibilityID.newPlaylistSave].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 20))

        app.navigationBars.buttons.firstMatch.tap() // back to Library
        element(AccessibilityID.library("playlists"), in: app).tap()
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Evening'")).firstMatch.tap()
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 20))
        keepScreenshot("playlist")
    }

    /// Not a check of every detail: each screen opens, and its picture is kept.
    @MainActor func testEveryMainScreenOpens() {
        let app = launch()
        openLibrary("albums", in: app)
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Joined Album'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        keepScreenshot("albums")
        album.tap()
        XCTAssertTrue(row("a01", in: app).waitForExistence(timeout: 20))
        keepScreenshot("album")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(element(AccessibilityID.library("songs"), in: app).waitForExistence(timeout: 20))
        keepScreenshot("library")

        for part in ["artists", "genres", "folders", "formats"] {
            element(AccessibilityID.library(part), in: app).tap()
            XCTAssertTrue(element(AccessibilityID.library("songs"), in: app).waitForNonExistence(timeout: 20), part)
            keepScreenshot(part)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(element(AccessibilityID.library("songs"), in: app).waitForExistence(timeout: 20), part)
        }
        openTab("Smart", in: app)
        XCTAssertTrue(app.staticTexts["Smart collections"].waitForExistence(timeout: 20))
        keepScreenshot("smart")
        openTab("Listen Now", in: app)
        XCTAssertTrue(app.buttons["Settings"].waitForExistence(timeout: 20))
        keepScreenshot("listen now")
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 20))
        keepScreenshot("settings")
    }
}
