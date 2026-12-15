import XCTest

/// The year in review, shown in UI tests only when `-UITestYearRecap` asks for it (it then tells
/// last year's story from sample transactions and offers its banner whatever today's date is).
final class YearRecapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testYearInReviewOpensFromTheBannerAndLaterFromTheThisMonthCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestYearRecap"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // The banner sits above the tabs and opens the story.
        let open = app.buttons["openYearRecap"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        let total = app.descendants(matching: .any)["yearRecapPage.total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)

        // Sample figures are never shared.
        XCTAssertFalse(app.buttons["shareYearRecapPage"].exists)

        // Swiping moves through the story; Back returns.
        app.swipeLeft()
        let categories = app.descendants(matching: .any)["yearRecapPage.topCategories"].firstMatch
        XCTAssertTrue(categories.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["yearRecapBack"].tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)

        // Closing the story leaves the tabs, without the banner: it has done its job.
        app.buttons["closeYearRecap"].tap()
        XCTAssertTrue(app.tabBars.buttons["Insights"].waitForExistence(timeout: 5))
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: open)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, app.debugDescription)

        // The story is still reachable from the This month card on Insights, and can be stepped through to the end.
        app.tabBars.buttons["Insights"].tap()
        let entry = app.buttons["yearRecapEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), app.debugDescription)
        entry.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)
        let next = app.buttons["yearRecapNext"]
        for _ in 0..<8 where next.exists && next.isHittable {
            next.tap()
        }
        // Done on the last screen closes the story, back to Insights, where the row is in the card.
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: entry)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 5), .completed, app.debugDescription)
    }
}
