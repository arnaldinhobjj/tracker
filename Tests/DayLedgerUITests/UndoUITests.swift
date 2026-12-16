import XCTest

/// The Undo bar: after deleting a payment added by hand, Undo brings it back to Today; after a
/// category change, Undo puts the old category back.
final class UndoUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
    }

    @MainActor
    private func row(_ merchant: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", merchant)).firstMatch
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestUndoBar"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        return app
    }

    @MainActor
    func testADeletedPaymentComesBackWithUndo() {
        let app = launch()
        let add = app.buttons["addPayment"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        add.tap()
        let amount = app.textFields["manualPaymentAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        amount.tap()
        amount.typeText("2.40")
        let merchant = app.textFields["manualPaymentMerchant"]
        merchant.tap()
        merchant.typeText("Flower stall")
        app.buttons["manualPaymentSave"].tap()

        let added = row("Flower stall", in: app)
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
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Delete payment", "manualPaymentDelete"))
            .firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()

        let undo = app.buttons["undoButton"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(row("Flower stall", in: app).exists, "Deleted first")
        undo.tap()

        let back = row("Flower stall", in: app)
        scrollTo(back, in: app)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Undo brought the payment back")
        XCTAssertFalse(undo.exists, "The bar goes once used")
    }
}
