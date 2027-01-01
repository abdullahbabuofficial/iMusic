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

    /// A tap during an animation can get lost, so it is checked and done again.
    @MainActor func goBack(to target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 {
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
            if target.waitForExistence(timeout: 8) { return }
        }
        XCTFail("still not back at \(target)")
    }

    /// The system audit gives a different answer now and then. A problem counts when it is found twice,
    /// and a third time after a fresh start of the app. A real one is always found.
    /// - Parameter reopen: goes back to this screen after the start.
    @MainActor func audit(_ app: XCUIApplication, reopen: @MainActor (XCUIApplication) -> Void) throws {
        @MainActor func problems() throws -> [String: String] {
            var found: [String: String] = [:]
            let tabBar = app.tabBars.firstMatch, isPad = UIDevice.current.userInterfaceIdiom == .pad
            let barTop = tabBar.exists && tabBar.frame.minY > app.frame.midY ? tabBar.frame.minY : .infinity
            try askSystem(app) { issue in
                // Without an element it is about the system's glass bar, with a row passing behind it.
                // The contrast of our own colors is tested in DesignSystemTests.
                if issue.auditType == .contrast && issue.element == nil {
                    print("AUDIT left out: \(issue.detailedDescription)")
                    return true
                }
                // iOS fades a row that slides under the tab bar. It is read after scrolling, not there.
                if issue.auditType == .contrast, let element = issue.element, element.frame.maxY > barTop { return true }
                // The tabs at the top of an iPad are the system's UILabel. iMusic makes none: all its text is SwiftUI.
                if isPad, issue.auditType == .dynamicType, issue.element == nil, issue.detailedDescription.contains("UILabel") { return true }
                let problem = "\(issue.compactDescription) | \(issue.detailedDescription) | \(issue.element?.label ?? "no element")"
                found[problem] = issue.element.map { "\($0.frame)" } ?? ""
                return true
            }
            return found
        }
        let first = try problems()
        guard !first.isEmpty else { return }
        let second = try problems()
        let both = first.filter { second[$0.key] != nil }
        print("AUDIT once: \(first) twice: \(both)")
        guard !both.isEmpty else { return }
        app.terminate()
        app.launch()
        reopen(app)
        let third = try problems()
        let real = both.filter { third[$0.key] != nil }
        print("AUDIT after a fresh start: \(third)")
        XCTAssertTrue(real.isEmpty, real.map { "\($0.key) at \($0.value)" }.sorted().joined(separator: "\n"))
    }

    /// The audit tool now and then says "Invalid target app" (-902) about an app that runs.
    /// That is asked once more. An app that stopped is a failure.
    @MainActor private func askSystem(_ app: XCUIApplication, _ issue: @escaping (XCUIAccessibilityAuditIssue) throws -> Bool) throws {
        do {
            try app.performAccessibilityAudit(for: .all, issue)
        } catch let error as NSError where error.domain == "com.apple.accessibilityAudit" && error.code == -902 {
            XCTAssertEqual(app.state, .runningForeground, "the app stopped during the audit")
            print("AUDIT asked again: \(error.localizedDescription)")
            app.activate()
            try app.performAccessibilityAudit(for: .all, issue)
        }
    }

    /// Saved with the results of every run, so a person can look at the real screens.
    @MainActor func keepScreenshot(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
