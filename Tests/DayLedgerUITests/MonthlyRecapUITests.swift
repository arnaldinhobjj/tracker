import XCTest

/// Last month's recap, shown in UI tests only when `-UITestRecap` asks for it (it then runs on
/// months of sample transactions and offers its banner whatever today's date is).
final class MonthlyRecapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testRecapOpensFromTheBannerAndLaterFromTheThisMonthCard() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestRecap"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // The banner sits above the tabs and opens the story.
        let open = app.buttons["openMonthlyRecap"]
        XCTAssertTrue(open.waitForExistence(timeout: 5), app.debugDescription)
        open.tap()
        let total = app.descendants(matching: .any)["recapPage.total"].firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)

        // Each screen can be shared as an image (percentages and days only), once it is drawn.
        let share = app.buttons["shareRecapPage"]
        let shareReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: share)
        XCTAssertEqual(XCTWaiter().wait(for: [shareReady], timeout: 5), .completed, app.debugDescription)

        // Swiping moves through the story; Back returns.
        app.swipeLeft()
        let topCategory = app.descendants(matching: .any)["recapPage.topCategory"].firstMatch
        XCTAssertTrue(topCategory.waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["recapBack"].tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)

        // Closing the story leaves the tabs, without the banner: it has done its job.
        app.buttons["closeMonthlyRecap"].tap()
        XCTAssertTrue(app.tabBars.buttons["Insights"].waitForExistence(timeout: 5))
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: open)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, app.debugDescription)

        // The recap is still reachable from the This month card on Insights, and can be stepped through to the end.
        app.tabBars.buttons["Insights"].tap()
        let entry = app.buttons["monthlyRecapEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), app.debugDescription)
        entry.tap()
        XCTAssertTrue(total.waitForExistence(timeout: 5), app.debugDescription)
        let next = app.buttons["recapNext"]
        for _ in 0..<6 where next.exists && next.isHittable {
            next.tap()
        }
        // Done on the last screen closes the story, back to Insights, where the row is in the card.
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: entry)
        XCTAssertEqual(XCTWaiter().wait(for: [back], timeout: 5), .completed, app.debugDescription)
    }
}
