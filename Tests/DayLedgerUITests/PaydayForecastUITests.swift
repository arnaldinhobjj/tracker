import XCTest

/// Until payday: with sample data (monthly pay, balances and months of spending), Insights shows
/// the forecast card, and "How it's worked out" opens the page that explains it.
final class PaydayForecastUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testInsightsForecastsTheMoneyLeftOnPayday() {
        let app = XCUIApplication()
        // Sample data mode for this run only (the argument domain isn't saved), so there are
        // paydays to go on, which the mock bank hasn't got.
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        // Today's refresh syncs the sample bank, which fetches its balances too.
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        // The card is below the Balances card: slow swipes until the list has rendered it.
        let range = app.descendants(matching: .any)["paydayForecastRange"].firstMatch
        for _ in 0..<24 where !(range.exists && range.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(range.waitForExistence(timeout: 5), app.debugDescription)
        let value = (range.value as? String) ?? ""
        XCTAssertTrue(value.contains("£"), "Forecast was \(value)")

        let how = app.buttons["paydayForecastHow"].firstMatch
        for _ in 0..<4 where !(how.exists && how.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(how.waitForExistence(timeout: 5), app.debugDescription)
        how.tap()

        XCTAssertTrue(app.navigationBars["Until payday"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["paydayForecastSummary"].firstMatch.waitForExistence(timeout: 5))
    }
}
