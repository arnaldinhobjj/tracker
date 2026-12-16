import XCTest

/// The suggested question chips in Insights → DayLedger AI. AI is off in UI tests, so a launch
/// argument shows them anyway; a chip opens the question page.
final class InsightsQuestionChipsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testChipsShowInInsightsAndOpenTheQuestionPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestAIChips"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        let chip = app.descendants(matching: .any)["insightsSuggestedQuestion"].firstMatch
        for _ in 0..<6 where !(chip.exists && chip.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(chip.waitForExistence(timeout: 5), app.debugDescription)
        chip.tap()
        XCTAssertTrue(app.descendants(matching: .any)["spendingQuestion"].firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)
    }
}
