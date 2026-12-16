import XCTest

/// Splitting a payment from its page: the parts must add up, the page lists them, and Today shows
/// each part as a payment of its own that opens the whole payment.
final class SplitPaymentUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAPaymentCanBeSplitIntoParts() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // Today's Costa Coffee payment (the CI simulator is a small iPhone SE: scroll to it).
        let costa = row("Costa Coffee", in: app)
        scrollTo(costa, in: app)
        XCTAssertTrue(costa.exists, screen(app))
        // The identifier can land on a row and on its texts: count what matches before the split.
        let rowsBefore = costaRows(in: app).count
        costa.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), screen(app))

        let split = app.buttons["splitPayment"]
        scrollTo(split, in: app)
        XCTAssertTrue(split.exists, screen(app))
        split.tap()

        // Two even parts to start with: they add up, so Save is on.
        let save = app.buttons["splitSave"]
        XCTAssertTrue(save.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(save.isEnabled)
        XCTAssertEqual(app.textFields.matching(identifier: "splitPartAmount").count, 2, screen(app))

        // Too much in the first part: Save turns off until the amounts add up again.
        let first = app.textFields.matching(identifier: "splitPartAmount").firstMatch
        first.tap()
        first.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "999")
        XCTAssertFalse(save.isEnabled, screen(app))
        let evenly = app.buttons["splitEvenly"]
        scrollTo(evenly, in: app)
        evenly.tap()
        XCTAssertTrue(save.isEnabled, screen(app))
        save.tap()

        // The page lists the parts.
        let parts = app.descendants(matching: .any).matching(identifier: "splitPart")
        XCTAssertTrue(parts.firstMatch.waitForExistence(timeout: 5), screen(app))
        XCTAssertEqual(parts.count, 2, screen(app))

        // Today shows two Costa Coffee payments now, and either opens the whole payment.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row("Costa Coffee", in: app).waitForExistence(timeout: 5), screen(app))
        let rows = costaRows(in: app)
        XCTAssertEqual(rows.count, rowsBefore * 2, "Before: \(rowsBefore) " + screen(app))
        let second = rows.element(boundBy: rows.count - 1)
        scrollTo(second, in: app)
        second.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "splitPart").firstMatch.waitForExistence(timeout: 5),
                      screen(app))
    }

    @MainActor
    private func row(_ merchant: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", merchant)).firstMatch
    }

    @MainActor
    private func costaRows(in app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", "Costa Coffee"))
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
