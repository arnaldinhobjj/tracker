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

        // The card is right below the Balances card, which shows once the sync has fetched the
        // balances. Slow swipes, so momentum doesn't carry either past the screen between checks.
        let balances = app.descendants(matching: .any)["balancesTotal"].firstMatch
        let range = app.descendants(matching: .any)["paydayForecastRange"].firstMatch
        for _ in 0..<30 where !(balances.exists && balances.isHittable) {
            // Once the forecast card below it is on screen, the Balances card is above: stop.
            if range.exists && range.isHittable { break }
            app.swipeUp(velocity: .slow)
        }
        // The balances can arrive after the swipes went past their card: look back up for it.
        for _ in 0..<6 where !(balances.exists && balances.isHittable) {
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(balances.waitForExistence(timeout: 10), "No Balances card. On screen: \(onScreen(app))")

        for _ in 0..<12 where !(range.exists && range.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(range.waitForExistence(timeout: 5), "No Until payday card. On screen: \(onScreen(app))")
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

    @MainActor
    func testTodayShowsTheForecastAndOpensItsPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // Under the hero card, once the balances are in and the forecast is worked out.
        let row = app.descendants(matching: .any)["todayPaydayForecast"].firstMatch
        for _ in 0..<8 where !row.waitForExistence(timeout: 3) || !row.isHittable {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10), "No Until payday row. On screen: \(onScreen(app))")
        XCTAssertTrue(((row.value as? String) ?? "").contains("£"), "Row was \(String(describing: row.value))")
        row.tap()
        XCTAssertTrue(app.navigationBars["Until payday"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// The identifiers and labels on screen in one line: CI's log keeps only an error's first line.
    @MainActor
    private func onScreen(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex.prefix(150).compactMap { element -> String? in
            let text = element.identifier.isEmpty ? element.label : element.identifier
            return text.isEmpty ? nil : text
        }
        .joined(separator: " | ")
    }
}
