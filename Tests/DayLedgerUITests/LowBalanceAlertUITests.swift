import XCTest

/// Settings → Notifications → Low balance warning: the switch is there, and off until turned on.
final class LowBalanceAlertUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLowBalanceSwitchIsOffAtFirst() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // In the middle of a long form: slow swipes, so momentum can't carry the row past the small screen.
        let toggle = app.descendants(matching: .any).matching(identifier: "lowBalance").firstMatch
        for _ in 0..<40 where !(toggle.exists && toggle.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), screen(app))
        XCTAssertEqual(toggle.value as? String, "0", "The low balance warning starts switched off")
        XCTAssertFalse(app.descendants(matching: .any)["lowBalanceThreshold"].exists, "The amount shows only once it's on")
        XCTAssertTrue(app.staticTexts["Low balance warning"].exists || toggle.label == "Low balance warning", screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
