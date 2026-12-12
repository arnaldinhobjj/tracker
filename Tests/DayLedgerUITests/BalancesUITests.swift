import XCTest

/// Account balances: after the mock bank syncs, Insights shows a Balances card with the total.
final class BalancesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testInsightsShowsTheAccountsBalance() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        // Today's refresh syncs the mock bank, which fetches its balances too.
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        // The Balances card is below the Goals card: scroll until the list has rendered it. Slow
        // swipes, so momentum doesn't carry it past the screen between checks.
        let total = app.descendants(matching: .any)["balancesTotal"].firstMatch
        for _ in 0..<20 where !(total.exists && total.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)
        let value = (total.value as? String) ?? ""
        XCTAssertTrue(value.contains("£1,234.56"), "Total was \(value)")

        let row = app.descendants(matching: .any)["balanceRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("Current account"), "Row was \(row.label)")
    }
}
