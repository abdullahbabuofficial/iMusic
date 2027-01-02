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

        app.buttons[AccessibilityID.playerNext].firstMatch.tap()
        XCTAssertTrue(title.wait(for: \.label, toEqual: "First Light", timeout: 10), "now \(title.label)")

        element(AccessibilityID.playerQueue, in: app).tap()
        XCTAssertTrue(app.staticTexts["Up Next"].waitForExistence(timeout: 10))
        keepScreenshot("up next")
        element(AccessibilityID.playerLyrics, in: app).tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'No lyrics in this file'")).firstMatch.waitForExistence(timeout: 10))
        keepScreenshot("lyrics")
        element(AccessibilityID.playerLyrics, in: app).tap() // closes the panel
        // The test songs last 12 seconds. A paused one stays, so there is time to measure it.
        let playPause = app.buttons[AccessibilityID.playerPlayPause].firstMatch
        XCTAssertEqual(playPause.label, "Pause", "it is playing")
        playPause.tap()
        XCTAssertTrue(element(AccessibilityID.playerWaveform, in: app).waitForExistence(timeout: 90), "the song was never measured")
        keepScreenshot("player with waveform")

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
        app.buttons[AccessibilityID.addToPlaylist].firstMatch.tap()
        app.buttons[AccessibilityID.newPlaylist].firstMatch.tap()
        let name = app.textFields[AccessibilityID.newPlaylistName]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Evening")
        app.buttons[AccessibilityID.newPlaylistSave].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 20))

        XCTAssertTrue(app.navigationBars["Add to Playlist"].waitForNonExistence(timeout: 10), "the sheet must close too")
        let playlists = element(AccessibilityID.library("playlists"), in: app)
        goBack(to: playlists, in: app)
        playlists.tap()
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Evening'")).firstMatch.tap()
        XCTAssertTrue(row("aac", in: app).waitForExistence(timeout: 20))
        keepScreenshot("playlist")

        // Out of the playlist, and still in the library.
        let song = row("aac", in: app), remove = app.buttons[AccessibilityID.removeFromPlaylist].firstMatch
        song.swipeLeft()
        if !remove.waitForExistence(timeout: 10) { song.swipeLeft() } // a slow Mac can miss the first swipe
        remove.tap()
        XCTAssertTrue(app.staticTexts["No songs yet"].waitForExistence(timeout: 15))
        XCTAssertFalse(element(AccessibilityID.undoButton, in: app).exists, "nothing was removed from the library")
        goBack(to: playlists, in: app)
        openSongs(in: app)
    }

    @MainActor func testSmartPlaylistFillsItself() {
        let app = launch()
        openSongs(in: app)
        openTab("Smart", in: app)
        app.buttons[AccessibilityID.newSmartPlaylist].firstMatch.tap()
        let name = app.textFields[AccessibilityID.newPlaylistName]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Best sound")
        name.typeText("\n") // closes the keyboard
        app.buttons[AccessibilityID.addRule].firstMatch.tap()
        app.buttons[AccessibilityID.ruleKind("hiRes")].firstMatch.tap()
        keepScreenshot("rules")
        app.buttons[AccessibilityID.newPlaylistSave].tap()
        XCTAssertTrue(row("hires", in: app).waitForExistence(timeout: 20))
        XCTAssertFalse(row("aac", in: app).exists)
        keepScreenshot("smart playlist")
    }

    @MainActor func testSelectSeveralSongs() {
        let app = launch()
        openSongs(in: app)
        app.buttons[AccessibilityID.select].firstMatch.tap()
        let remove = app.buttons[AccessibilityID.selectedRemove], first = row("aac", in: app), second = row("a01", in: app)
        XCTAssertTrue(remove.waitForExistence(timeout: 20))
        XCTAssertFalse(remove.isEnabled, "nothing is selected yet")
        first.tap()
        second.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 10))
        XCTAssertTrue(first.isSelected)
        keepScreenshot("selecting")
        remove.tap()

        // Both leave together, and one Undo brings both back.
        XCTAssertTrue(first.waitForNonExistence(timeout: 15))
        XCTAssertTrue(second.waitForNonExistence(timeout: 15))
        app.buttons[AccessibilityID.undoButton].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(second.waitForExistence(timeout: 15))

        // The tabs are back, and Select All marks everything.
        openTab("Library", in: app)
        if !app.buttons[AccessibilityID.select].firstMatch.waitForExistence(timeout: 5) { openSongs(in: app) }
        app.buttons[AccessibilityID.select].firstMatch.tap()
        app.buttons[AccessibilityID.selectAll].firstMatch.tap()
        XCTAssertTrue(first.isSelected && second.isSelected)
        app.buttons[AccessibilityID.selectDone].firstMatch.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 10))
    }

    /// Not a check of every detail: each screen opens, and its picture is kept.
    @MainActor func testEveryMainScreenOpens() {
        let app = launch()
        openLibrary("albums", in: app)
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Joined Album'")).firstMatch
        XCTAssertTrue(album.waitForExistence(timeout: 30))
        keepScreenshot("albums")
        album.tap()
        XCTAssertTrue(row("a02", in: app).waitForExistence(timeout: 20))
        keepScreenshot("album")
        goBack(to: album, in: app)
        goBack(to: element(AccessibilityID.library("songs"), in: app), in: app)
        keepScreenshot("library")

        for part in ["artists", "genres", "folders", "formats"] {
            element(AccessibilityID.library(part), in: app).tap()
            XCTAssertTrue(element(AccessibilityID.library("songs"), in: app).waitForNonExistence(timeout: 20), part)
            keepScreenshot(part)
            goBack(to: element(AccessibilityID.library("songs"), in: app), in: app)
        }
        openTab("Smart", in: app)
        XCTAssertTrue(app.staticTexts["Smart collections"].waitForExistence(timeout: 20))
        keepScreenshot("smart")
        openTab("Listen Now", in: app)
        XCTAssertTrue(app.buttons[AccessibilityID.settings].waitForExistence(timeout: 20))
        keepScreenshot("listen now")
        app.buttons[AccessibilityID.settings].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Playback"].waitForExistence(timeout: 20))
        keepScreenshot("settings")
    }
}
