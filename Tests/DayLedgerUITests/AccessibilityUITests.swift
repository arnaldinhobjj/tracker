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
        // The mock bank has one day of payments, so the merchant must be one of them: the chart
        // shows only when something was spent there in the last 12 months.
        app.launchArguments = ["-UITestMockData", "-UITestOpenItem", "merchant:Pret A Manger"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Pret A Manger"].waitForExistence(timeout: 15), app.debugDescription)

        // The chart comes after the page's figures, so it starts below an iPhone SE's screen. The
        // page is a sheet over Today: swipe its own list, not whatever is under the screen's middle.
        // The chart is found by its identifier or by the description VoiceOver reads for it.
        let chart = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'historyMonthsChart' OR label CONTAINS 'Pret A Manger by month'")).firstMatch
        let page = app.collectionViews.containing(.any, identifier: "merchantThisMonth").firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 5), Self.summary(app))
        for _ in 0..<16 where !(chart.exists && chart.isHittable) {
            page.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(chart.waitForExistence(timeout: 5), Self.summary(app))
        XCTAssertTrue(chart.label.contains("Pret A Manger"), "Chart was \(chart.label)")
    }

    /// One line naming the elements that carry an identifier or a label, since CI logs keep only
    /// an assertion's first line.
    @MainActor
    private static func summary(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex
            .filter { !$0.identifier.isEmpty || !$0.label.isEmpty }
            .map { "\($0.elementType.rawValue):\($0.identifier)/\($0.label.prefix(30))" }
            .joined(separator: " | ")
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
