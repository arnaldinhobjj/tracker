import XCTest

/// The spending calendar (from This month's "See all" page) and the fuller bills calendar (from
/// Regular payments). Which days are shaded or due is covered by SpendingCalendarTests and
/// BillsCalendarTests; these check the pages open and show their parts.
final class SpendingCalendarUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSpendingCalendarShowsTheMonthAndTodaysPayments() {
        // The mock bank's payments are all today, so today's day is selected with payments.
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        openInsights(app)
        let seeAll = app.buttons["seeAll.thisMonth"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), app.debugDescription)
        seeAll.tap()

        let calendarLink = app.buttons["spendingCalendar"]
        XCTAssertTrue(calendarLink.waitForExistence(timeout: 5), app.debugDescription)
        calendarLink.tap()
        XCTAssertTrue(app.navigationBars["Spending calendar"].waitForExistence(timeout: 5), app.debugDescription)

        XCTAssertTrue(app.staticTexts["spendingCalendarMonthTitle"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["spendingCalendarTotal"].firstMatch.exists, app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["spendingCalendarNoSpendDays"].firstMatch.exists, app.debugDescription)
        // It opens on this month, and there's nothing after it.
        XCTAssertFalse(app.buttons["spendingCalendarNextMonth"].isEnabled)
        XCTAssertGreaterThanOrEqual(app.buttons.matching(identifier: "spendingCalendarDay").count, 1)

        let payment = app.descendants(matching: .any)["spendingCalendarPayment"].firstMatch
        for _ in 0..<6 where !(payment.exists && payment.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(payment.waitForExistence(timeout: 5), app.debugDescription)

        app.navigationBars["Spending calendar"].buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["spendingCalendar"].waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testBillsCalendarShowsTotalsAndBillsAndSubscriptionsApart() {
        // Sample data mode for this run only: the mock bank has no payments that repeat.
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        openInsights(app)
        let seeAll = app.buttons["seeAll.regularPayments"]
        for _ in 0..<30 where !(seeAll.exists && seeAll.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(seeAll.waitForExistence(timeout: 5), app.debugDescription)
        seeAll.tap()
        XCTAssertTrue(app.navigationBars["Regular payments"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["billsCalendar"].tap()
        XCTAssertTrue(app.navigationBars["Bills calendar"].waitForExistence(timeout: 5), app.debugDescription)

        for identifier in ["billsCalendarMonthDue", "billsCalendarDueThisWeek", "billsCalendarBillsTotal",
                           "billsCalendarSubscriptionsTotal"] {
            let element = app.descendants(matching: .any)[identifier].firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 5), "\(identifier) missing: \(app.debugDescription)")
        }
        let bills = app.descendants(matching: .any)["billsCalendarBillsTotal"].firstMatch
        XCTAssertTrue("\(bills.label) \((bills.value as? String) ?? "")".contains("£"), bills.label)

        // Only subscriptions on the calendar, then everything again.
        let picker = app.segmentedControls["billsCalendarKind"]
        for _ in 0..<4 where !(picker.exists && picker.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(picker.waitForExistence(timeout: 5), app.debugDescription)
        picker.buttons["Subscriptions"].tap()
        XCTAssertTrue(picker.buttons["Subscriptions"].isSelected)
        picker.buttons["All"].tap()
        XCTAssertTrue(picker.buttons["All"].isSelected)
    }

    @MainActor
    private func openInsights(_ app: XCUIApplication) {
        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5), app.debugDescription)
    }
}
