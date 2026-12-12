import XCTest

/// VoiceOver descriptions of the charts and cards, and the Insights tab at the largest text size.
final class AccessibilityUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A merchant's month-by-month chart says what it shows.
    @MainActor
    func testTheMerchantChartIsDescribed() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestOpenItem", "merchant:PureGym"]
        app.launch()
        XCTAssertTrue(app.navigationBars["PureGym"].waitForExistence(timeout: 15), app.debugDescription)

        // The chart comes after the page's figures, so it starts below an iPhone SE's screen.
        let chart = app.descendants(matching: .any)["historyMonthsChart"].firstMatch
        for _ in 0..<12 where !(chart.exists && chart.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(chart.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(chart.label.contains("PureGym"), "Chart was \(chart.label)")
    }

    /// At the largest accessibility text size the Insights cards still open, and the month's page
    /// still has its chart.
    @MainActor
    func testInsightsWorkAtTheLargestTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5), app.debugDescription)

        // With large text the card's "See all" sits under its heading rather than beside it.
        let seeAll = app.buttons["seeAll.thisMonth"]
        for _ in 0..<8 where !(seeAll.exists && seeAll.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(seeAll.isHittable, app.debugDescription)
        seeAll.tap()

        let chart = app.descendants(matching: .any)["dailyChart"].firstMatch
        for _ in 0..<20 where !(chart.exists && chart.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(chart.waitForExistence(timeout: 5), app.debugDescription)
        // The chart grows with the text, so its labels keep their room.
        XCTAssertGreaterThan(chart.frame.height, 250, "Chart was \(chart.frame)")
    }
}
