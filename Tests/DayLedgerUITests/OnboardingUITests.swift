import XCTest

/// First-run onboarding, shown in UI tests only when `-UITestOnboarding` asks for it.
final class OnboardingUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testOnboardingLeadsToTheTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestOnboarding"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Welcome to DayLedger"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.tabBars.firstMatch.exists, "The tabs come after onboarding")
        app.buttons["onboardingPrimary"].tap()

        // The mock bank is already connected, so this step only offers to continue.
        XCTAssertTrue(app.staticTexts["Connect your bank"].waitForExistence(timeout: 5))
        app.buttons["onboardingPrimary"].tap()

        XCTAssertTrue(app.staticTexts["Get your spending summaries"].waitForExistence(timeout: 5))
        app.buttons["onboardingSkip"].tap()

        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
    }
}
