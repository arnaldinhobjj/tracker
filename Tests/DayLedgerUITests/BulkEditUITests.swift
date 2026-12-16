import XCTest

/// All transactions → Select: pick payments, move them to another category in one go, then leave
/// every shown payment out of spending. Each change says what it did.
final class BulkEditUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPickedPaymentsCanBeMovedAndLeftOutOfSpending() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let allTransactions = app.buttons["allTransactions"]
        for _ in 0..<10 where !(allTransactions.exists && allTransactions.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5))

        let select = app.buttons["historySelect"]
        XCTAssertTrue(select.waitForExistence(timeout: 5), app.debugDescription)
        select.tap()

        // Nothing picked yet: the actions wait for a pick.
        let category = app.buttons["bulkCategory"]
        XCTAssertTrue(category.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(category.isEnabled, "Nothing picked yet")

        let rows = app.descendants(matching: .any).matching(identifier: "historySelectableRow")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
        rows.element(boundBy: 0).tap()
        rows.element(boundBy: 1).tap()
        XCTAssertTrue(wait(for: app.staticTexts["historySelectedCount"], label: "2 selected"), app.debugDescription)

        category.tap()
        let includeFuture = app.switches["bulkIncludeFuture"]
        XCTAssertTrue(includeFuture.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(includeFuture.value as? String, "0", "New payments follow only when asked")
        // None of the mock payments is a bill.
        let bills = app.buttons["bulkCategory-bills"]
        for _ in 0..<6 where !(bills.exists && bills.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        bills.tap()

        let summary = app.descendants(matching: .any)["bulkEditSummary"].firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(summary.label.contains("2 payments moved to Bills"), "Summary: \(summary.label)")
        // Select mode ended with the change: rows open again.
        XCTAssertTrue(app.descendants(matching: .any)["historyRow"].firstMatch.waitForExistence(timeout: 5),
                      app.debugDescription)

        // Every shown payment out of spending at once.
        select.tap()
        let selectAll = app.buttons["historySelectAll"]
        XCTAssertTrue(selectAll.waitForExistence(timeout: 5), app.debugDescription)
        selectAll.tap()
        app.buttons["bulkSpending"].tap()
        let leaveOut = app.buttons.matching(
            NSPredicate(format: "identifier == 'bulkDontCountInSpending' OR label == \"Don't count in spending\"")).firstMatch
        XCTAssertTrue(leaveOut.waitForExistence(timeout: 5), app.debugDescription)
        leaveOut.tap()
        let leftOut = NSPredicate(format: "label CONTAINS 'left out of spending'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: leftOut, object: summary)], timeout: 5),
                       .completed, "Summary: \(summary.label)")
    }

    @MainActor
    private func wait(for element: XCUIElement, label: String) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: 5) == .completed
    }
}
