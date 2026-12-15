import XCTest

/// Settings → Help & feedback: Email support, Privacy policy and Rate DayLedger.
final class SupportUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testHelpAndFeedbackRowsAreInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestSupportLinks"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // Low in a long form: slow swipes, so momentum can't carry the rows past the small screen.
        let rate = row(app, "rateApp")
        for _ in 0..<40 where !(rate.exists && rate.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(rate.isHittable, screen(app))
        XCTAssertTrue(row(app, "emailSupport").exists, screen(app))
        XCTAssertTrue(row(app, "privacyPolicy").exists, screen(app))
    }

    @MainActor
    func testRateIsHiddenWithoutAnAppID() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        let email = row(app, "emailSupport")
        for _ in 0..<40 where !(email.exists && email.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(email.isHittable, screen(app))
        // CI builds leave DL_APP_STORE_ID and DL_PRIVACY_URL empty.
        XCTAssertFalse(row(app, "rateApp").exists, screen(app))
        XCTAssertFalse(row(app, "privacyPolicy").exists, screen(app))
    }

    /// A row by identifier, whatever element type SwiftUI gives it (links can show as buttons or links).
    @MainActor
    private func row(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
