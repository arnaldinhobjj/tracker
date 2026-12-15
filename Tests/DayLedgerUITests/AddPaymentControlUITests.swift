import XCTest

/// The Control Centre's "Add payment" control opens the Add payment form over Today, and a payment
/// added there shows on Today. UI tests ask for it with `-UITestQuickAction addPayment`, the way
/// they ask for the Home Screen quick actions.
final class AddPaymentControlUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheControlOpensTheFormAndThePaymentIsListedOnToday() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestQuickAction", "addPayment"]
        app.launch()

        let amount = app.textFields["manualPaymentAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 15), app.debugDescription)
        amount.tap()
        amount.typeText("2.80")
        let merchant = app.textFields["manualPaymentMerchant"]
        merchant.tap()
        merchant.typeText("Coffee cart")
        app.buttons["manualPaymentSave"].tap()

        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 5), "The form closes onto Today. \(app.debugDescription)")
        let row = app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", "Coffee cart")).firstMatch
        for _ in 0..<10 where !(row.exists && row.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
    }
}
