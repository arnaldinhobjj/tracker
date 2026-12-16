import XCTest

/// "Compare two months" from the Categories page (Plan 2 task 35).
final class MonthCompareUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCategoriesComparesLastMonthWithThisOne() {
        let app = XCUIApplication()
        // Sample data mode: months of spending, which the mock bank (one day of payments) hasn't got.
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        let seeAll = app.buttons["seeAll.categories"].firstMatch
        for _ in 0..<20 where !(seeAll.exists && seeAll.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), "No Categories card. On screen: \(onScreen(app))")
        seeAll.tap()

        let compare = app.buttons["compareMonths"]
        for _ in 0..<10 where !(compare.exists && compare.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(compare.waitForExistence(timeout: 5), "No compare link. On screen: \(onScreen(app))")
        compare.tap()

        XCTAssertTrue(app.navigationBars["Compare months"].waitForExistence(timeout: 5), app.debugDescription)
        let row = app.descendants(matching: .any)["compareRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "No rows. On screen: \(onScreen(app))")
        XCTAssertTrue(((row.value as? String) ?? "").contains("£"), "Row was \(String(describing: row.value))")
    }

    /// The identifiers and labels on screen in one line: CI's log keeps only an error's first line.
    @MainActor
    private func onScreen(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex.prefix(150).compactMap { element -> String? in
            let text = element.identifier.isEmpty ? element.label : element.identifier
            return text.isEmpty ? nil : text
        }.joined(separator: " | ")
    }
}
