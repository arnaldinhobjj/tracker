import XCTest

/// The weekly review, which a tap on the weekly summary notification opens. UI tests open it
/// with `-UITestWeeklyReview` instead.
final class WeeklyReviewUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheThreeStepsCanBeSteppedThroughAndSkipped() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestWeeklyReview"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Weekly review"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Payments in Other"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Step 1 of 3"].exists)
        XCTAssertFalse(app.buttons["weeklyReview.back"].exists, "Nothing to go back to on the first step")

        // The buttons sit in a bar at the bottom of the sheet, so they are on screen on any iPhone.
        app.buttons["weeklyReview.skip"].tap()
        XCTAssertTrue(app.staticTexts["Budgets close to their limit"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Step 2 of 3"].exists)
        // The mock data has no budgets.
        XCTAssertTrue(app.descendants(matching: .any)["weeklyReview.allClear"].firstMatch.exists, app.debugDescription)

        app.buttons["weeklyReview.next"].tap()
        XCTAssertTrue(app.staticTexts["Savings goals"].waitForExistence(timeout: 5), app.debugDescription)

        app.buttons["weeklyReview.back"].tap()
        XCTAssertTrue(app.staticTexts["Budgets close to their limit"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["weeklyReview.skip"].tap()
        XCTAssertTrue(app.staticTexts["Step 3 of 3"].waitForExistence(timeout: 5), app.debugDescription)

        // "Done" on the last step closes the review, back to the app underneath.
        app.buttons["weeklyReview.next"].tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(app.navigationBars["Weekly review"].exists)
    }

    @MainActor
    func testTheReviewCanBeClosedPartWay() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestWeeklyReview"]
        app.launch()

        XCTAssertTrue(app.navigationBars["Weekly review"].waitForExistence(timeout: 15), app.debugDescription)
        app.buttons["weeklyReview.close"].tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertFalse(app.navigationBars["Weekly review"].exists)
    }
}
