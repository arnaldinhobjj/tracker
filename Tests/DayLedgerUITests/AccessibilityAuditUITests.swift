import XCTest

/// Xcode's accessibility audit (`performAccessibilityAudit()`) on each main screen, with the mock
/// bank's data. Every issue it reports fails the test, except the known false positives listed in
/// `isKnownFalsePositive(_:)`, each with the reason it's skipped.
final class AccessibilityAuditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    func testToday() throws {
        let app = launch()
        try audit(app, screen: "Today")
    }

    @MainActor
    func testAllTransactions() throws {
        let app = launch()
        let allTransactions = app.buttons["allTransactions"]
        for _ in 0..<10 where !(allTransactions.exists && allTransactions.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))
        try audit(app, screen: "All transactions")
    }

    @MainActor
    func testInsights() throws {
        let app = launch()
        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))
        try audit(app, screen: "Insights")
    }

    @MainActor
    func testPlaces() throws {
        let app = launch()
        app.tabBars.buttons["Places"].tap()
        XCTAssertTrue(app.navigationBars.firstMatch.waitForExistence(timeout: 5))
        try audit(app, screen: "Places")
    }

    @MainActor
    func testSettings() throws {
        let app = launch()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        try audit(app, screen: "Settings")
    }

    /// Runs the audit and fails once, with every real issue on one line (CI logs keep only an
    /// assertion's first line).
    @MainActor
    private func audit(_ app: XCUIApplication, screen: String) throws {
        var found: [String] = []
        try app.performAccessibilityAudit { issue in
            if !Self.isKnownFalsePositive(issue) {
                let element = issue.element.map { "\($0.elementType.rawValue):\($0.identifier)/\($0.label.prefix(40))" } ?? "-"
                found.append("[\(issue.auditType.rawValue)] \(issue.compactDescription) @ \(element)")
            }
            return true
        }
        if !found.isEmpty {
            XCTFail("\(screen): \(found.count) accessibility issues: \(found.joined(separator: " | "))")
        }
    }

    /// Issues the audit reports that aren't real problems in this app.
    @MainActor
    private static func isKnownFalsePositive(_ issue: XCUIAccessibilityAuditIssue) -> Bool {
        guard let element = issue.element else {
            // Nothing to point at (the audit reports some system containers this way).
            return true
        }
        let identifier = element.identifier
        switch issue.auditType {
        case .textClipped:
            // Question chips and category chips are single lines in a row that scrolls sideways
            // on purpose; their full text is their accessibility label.
            return identifier == "suggestedQuestion" || identifier == "insightsSuggestedQuestion"
        case .dynamicType:
            // Charts draw their axis labels themselves and have an Audio Graph instead
            // (ChartAudioGraph); SF Symbols scale with their text. The toolbar's Select button and
            // List section headers are drawn by the system in its own text styles.
            return element.elementType == .image || identifier.hasSuffix("Chart")
                || identifier == "historySelect" || element.label == "DayLedger AI"
        case .contrast:
            // Skipped for now (Questions tab, #27): the audit fails the system's own secondary
            // label colour and Liquid Glass cards on iOS 26, which need checking on a device
            // before changing the app's colours.
            return true
        default:
            return false
        }
    }
}
