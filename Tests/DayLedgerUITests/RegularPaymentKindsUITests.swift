import XCTest

/// Regular payments: with sample data (rent, energy, phone, Netflix, Spotify), the page lists
/// Subscriptions and Bills apart with their own totals, and a bill can be moved to Subscriptions
/// from its row (and back).
final class RegularPaymentKindsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSubscriptionsAndBillsAreListedApartAndAPaymentCanMove() {
        let app = XCUIApplication()
        // Sample data mode for this run only: the mock bank has no payments that repeat.
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        let seeAll = app.buttons["seeAll.regularPayments"]
        for _ in 0..<30 where !(seeAll.exists && seeAll.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), app.debugDescription)
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Regular payments"].waitForExistence(timeout: 5), app.debugDescription)

        let subscriptions = app.descendants(matching: .any)["subscriptionsTotal"].firstMatch
        let bills = app.descendants(matching: .any)["billsTotal"].firstMatch
        scroll(app, until: subscriptions)
        XCTAssertTrue(subscriptions.waitForExistence(timeout: 5), app.debugDescription)
        scroll(app, until: bills)
        XCTAssertTrue(bills.waitForExistence(timeout: 5), app.debugDescription)
        let billsBefore = text(of: bills)
        XCTAssertTrue(billsBefore.contains("£"), "Bills total was \(billsBefore)")

        // Move the phone bill to Subscriptions: the Bills total changes.
        let phone = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'recurringPayment' AND label CONTAINS 'EE Mobile'")).firstMatch
        scroll(app, until: phone)
        XCTAssertTrue(phone.waitForExistence(timeout: 5), app.debugDescription)
        move(phone, app)
        scroll(app, until: bills, up: true)
        XCTAssertNotEqual(text(of: bills), billsBefore, "Moving a bill didn't change the Bills total")

        // And back, which leaves the sample settings as they were.
        scroll(app, until: phone)
        move(phone, app)
        scroll(app, until: bills, up: true)
        XCTAssertEqual(text(of: bills), billsBefore)
    }

    /// Touch and hold the row, then "Move to …" in its menu.
    @MainActor
    private func move(_ row: XCUIElement, _ app: XCUIApplication) {
        row.press(forDuration: 1.2)
        let move = app.buttons["moveRegularPayment"].firstMatch
        XCTAssertTrue(move.waitForExistence(timeout: 5), app.debugDescription)
        move.tap()
        Thread.sleep(forTimeInterval: 1) // The row animates to its new section.
    }

    @MainActor
    private func text(of element: XCUIElement) -> String {
        "\(element.label) \((element.value as? String) ?? "")"
    }

    /// Scrolls one way, then the other, until `element` is on screen. Slow swipes, so momentum
    /// doesn't carry it past the screen between checks.
    @MainActor
    private func scroll(_ app: XCUIApplication, until element: XCUIElement, up: Bool = false) {
        for direction in [up, !up] {
            for _ in 0..<8 where !(element.exists && element.isHittable) {
                if direction { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            }
        }
    }
}
