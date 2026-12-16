import XCTest

/// A payment's page has a Receipt section whose menu offers the photo library (the simulator has
/// no camera or document scanner, so those two choices aren't there).
final class ReceiptUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAPaymentOffersToAddAReceipt() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let costa = app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", "Costa Coffee")).firstMatch
        scrollTo(costa, in: app)
        XCTAssertTrue(costa.exists, screen(app))
        costa.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), screen(app))

        let add = app.descendants(matching: .any).matching(identifier: "addReceipt").firstMatch
        scrollTo(add, in: app)
        XCTAssertTrue(add.exists, screen(app))
        add.tap()
        XCTAssertTrue(app.buttons["receiptFromLibrary"].waitForExistence(timeout: 5), screen(app))
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
    }

    /// The identifiers on screen, for a failure message (CI logs keep only its first line).
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex.prefix(60)
            .compactMap { $0.identifier.isEmpty ? nil : $0.identifier }.joined(separator: ",")
    }
}
