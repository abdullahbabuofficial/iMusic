import XCTest

/// Temporary: finds the row that the contrast check means, because the check does not name it.
extension SmokeTests {
    @MainActor func testProbeContrastRows() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTest"]
        app.launchEnvironment = ["LIBRARY": "standard"]
        app.launch()
        func row(_ name: String) -> XCUIElement { app.descendants(matching: .any)[AccessibilityID.songRow(name)].firstMatch }
        func audit(_ name: String) throws {
            var found = 0
            try app.performAccessibilityAudit(for: .contrast) { issue in
                found += 1
                print("PROBE: error: \(name) | \(issue.element?.label ?? "nil") | \(issue.element?.frame ?? .zero) | \(issue)")
                return true
            }
            print("PROBE: error: \(name): \(found) issues")
        }
        XCTAssertTrue(row("aac").waitForExistence(timeout: 40))
        _ = row("bangla").waitForExistence(timeout: 20)
        sleep(5)
        try audit("all rows, scan finished")
        for name in ["bangla", "hires", "wav", "long"] where row(name).exists && row(name).isHittable {
            row(name).swipeLeft()
            app.buttons["Remove"].firstMatch.tap()
            _ = app.buttons[AccessibilityID.undoButton].waitForNonExistence(timeout: 12)
            try audit("without \(name)")
        }
    }
}
