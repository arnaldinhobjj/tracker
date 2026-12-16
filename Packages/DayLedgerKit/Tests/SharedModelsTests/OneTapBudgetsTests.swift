@testable import SharedModels
import XCTest

final class OneTapBudgetsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func testOfferedWithTwoFullMonthsAndNoBudgets() {
        let now = date(12, 16)
        XCTAssertTrue(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: false, earliest: date(10, 1, 0), now: now, calendar: calendar))
        XCTAssertTrue(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: false, earliest: date(3, 5), now: now, calendar: calendar))
    }

    func testNotOfferedWithLessThanTwoFullMonths() {
        let now = date(12, 16)
        // From 2 October: October isn't a full month.
        XCTAssertFalse(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: false, earliest: date(10, 2), now: now, calendar: calendar))
        XCTAssertFalse(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: false, earliest: date(11, 1, 0), now: now, calendar: calendar))
        XCTAssertFalse(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: false, earliest: nil, now: now, calendar: calendar))
    }

    func testNotOfferedOnceThereAreBudgets() {
        XCTAssertFalse(BudgetCalculator.offersBudgetsFromAverage(hasBudgets: true, earliest: date(1, 1), now: date(12, 16), calendar: calendar))
    }
}
