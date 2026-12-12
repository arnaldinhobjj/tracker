import XCTest

/// Payments added by hand: the + on Today adds one to the list, and its page can edit or delete it.
final class ManualPaymentUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Scrolls Today until `element` is on screen (the CI simulator is a small iPhone SE).
    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
    }

    /// Today's row for the payment (a row reads as one element: merchant, amount, time).
    @MainActor
    private func row(_ merchant: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", merchant)).firstMatch
    }

    @MainActor
    func testAPaymentAddedByHandIsListedAndCanBeDeleted() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let add = app.buttons["addPayment"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        add.tap()

        let amount = app.textFields["manualPaymentAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        amount.tap()
        amount.typeText("3.20")
        let merchant = app.textFields["manualPaymentMerchant"]
        merchant.tap()
        merchant.typeText("Market stall")
        app.buttons["manualPaymentSave"].tap()

        // Back on Today, with the new payment in today's list.
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        let added = row("Market stall", in: app)
        scrollTo(added, in: app)
        XCTAssertTrue(added.waitForExistence(timeout: 5), app.debugDescription)
        added.tap()

        let edit = app.buttons["manualPaymentEdit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5), app.debugDescription)
        edit.tap()

        let delete = app.buttons["manualPaymentDelete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<5 where !delete.isHittable {
            app.swipeUp(velocity: .slow)
        }
        delete.tap()
        // The dialog's button (the form's own one has an identifier).
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Delete payment", "manualPaymentDelete"))
            .firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()

        // The page closes and the payment has gone from Today.
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(row("Market stall", in: app).exists, "Still listed after deleting")
    }
}
