import XCTest

final class AuditExperiment: AppTestCase {
    @MainActor func testVariants() throws {
        for variant in ["base", "scaled", "other", "long", "plain", "notrait", "base"] {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTest"]
            app.launchEnvironment = ["LIBRARY": "standard", "CHIP": variant]
            app.launch()
            openTab("Library", in: app)
            let line = element(AccessibilityID.library("songs"), in: app)
            _ = line.waitForExistence(timeout: 60)
            line.tap()
            _ = element(AccessibilityID.songRow(variant == "other" ? "a01" : "aac"), in: app).waitForExistence(timeout: 30)
            for round in 1...4 {
                let start = Date()
                var found: [String] = []
                do {
                    try app.performAccessibilityAudit(for: round == 4 ? .all : .dynamicType) { issue in
                        found.append("\(issue.auditType.rawValue)/\(issue.compactDescription)/\(issue.element?.label ?? "none")/\(issue.element.map { "\($0.frame)" } ?? "")")
                        return true
                    }
                } catch { found.append("ERROR \(error.localizedDescription)") }
                print("EXPERIMENT \(variant) \(round) \(Int(Date().timeIntervalSince(start)))s: \(found)")
            }
            app.terminate()
        }
    }
}
