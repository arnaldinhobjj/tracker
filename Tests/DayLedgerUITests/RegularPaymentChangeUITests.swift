import XCTest

/// Settings → Notifications → Price rises and new regular payments: the switch is there, and off until turned on.
final class RegularPaymentChangeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPriceRiseSwitchIsOffAtFirst() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // In the middle of a long form: slow swipes, so momentum can't carry the row past the small screen.
        let toggle = app.descendants(matching: .any).matching(identifier: "regularChanges").firstMatch
        for _ in 0..<40 where !(toggle.exists && toggle.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), screen(app))
        XCTAssertEqual(toggle.value as? String, "0", "Price rise alerts start switched off")
        XCTAssertTrue(toggle.label.contains("Price rises"), screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
