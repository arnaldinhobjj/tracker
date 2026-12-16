import XCTest

/// The Cash flow card on Insights and its page (Plan 2 task 23).
final class CashFlowUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testInsightsShowsCashFlowAndOpensEveryMonth() {
        let app = XCUIApplication()
        // Sample data mode for this run only: months of pay and spending, which the mock bank
        // (one day of payments) hasn't got.
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        // Slow swipes, so momentum doesn't carry the card past the screen between checks.
        let seeAll = app.buttons["seeAll.cashFlow"].firstMatch
        for _ in 0..<30 where !(seeAll.exists && seeAll.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), "No Cash flow card. On screen: \(onScreen(app))")
        XCTAssertTrue(app.descendants(matching: .any)["cashFlowChart"].firstMatch.exists, "No chart. On screen: \(onScreen(app))")
        seeAll.tap()

        XCTAssertTrue(app.navigationBars["Cash flow"].waitForExistence(timeout: 5), app.debugDescription)
        let month = app.descendants(matching: .any)["cashFlowMonth"].firstMatch
        XCTAssertTrue(month.waitForExistence(timeout: 5), "No months. On screen: \(onScreen(app))")
        XCTAssertTrue(((month.value as? String) ?? "").contains("£"), "Month was \(String(describing: month.value))")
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
