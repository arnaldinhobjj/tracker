import XCTest

/// Settings → Notifications → Spending pace alert: the switch is there, and off until turned on.
final class PaceAlertUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPaceAlertSwitchIsOffAtFirst() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // In the middle of a long form: slow swipes, so momentum can't carry the row past the small screen.
        let toggle = app.descendants(matching: .any).matching(identifier: "paceAlert").firstMatch
        for _ in 0..<40 where !(toggle.exists && toggle.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), screen(app))
        XCTAssertEqual(toggle.value as? String, "0", "The pace alert starts switched off")
        XCTAssertTrue(app.staticTexts["Spending pace alert"].exists || toggle.label == "Spending pace alert", screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
