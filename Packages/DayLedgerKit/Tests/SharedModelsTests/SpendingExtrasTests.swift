@testable import SharedModels
import XCTest

final class SpendingExtrasTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2024) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, direction: TransactionDirection = .debit,
                    bankCategory: String = "PURCHASE", excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: .shopping, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    func testWeekendSplit() throws {
        // Friday 1 March to Monday 4 March 2024.
        let days = [DailySpend(day: date(3, 1, 0), amountMinor: 1_000), DailySpend(day: date(3, 2, 0), amountMinor: 3_000),
                    DailySpend(day: date(3, 3, 0), amountMinor: 1_000), DailySpend(day: date(3, 4, 0), amountMinor: 0)]
        let split = try XCTUnwrap(SpendingInsights.weekendSplit(days, since: date(2, 1), calendar: calendar))
        XCTAssertEqual(split, WeekendSplit(weekendMinor: 4_000, weekendDays: 2, weekdayMinor: 1_000, weekdayDays: 2))
        XCTAssertEqual(split.weekendPerDayMinor, 2_000)
        XCTAssertEqual(split.weekdayPerDayMinor, 500)

        let fromSaturday = try XCTUnwrap(SpendingInsights.weekendSplit(days, since: date(3, 2, 9), calendar: calendar))
        XCTAssertEqual(fromSaturday.weekdayDays, 1, "Friday is before DayLedger's first transaction")
        XCTAssertNil(SpendingInsights.weekendSplit(days, since: nil, calendar: calendar))
        XCTAssertNil(WeekendSplit(weekendMinor: 0, weekendDays: 0, weekdayMinor: 0, weekdayDays: 0).weekendPerDayMinor)
    }

    func testRefunds() {
        let refunds = SpendingInsights.refunds([
            tx("Boots", 1_000, date(3, 1), direction: .credit), tx("Tesco", 250, date(3, 2), direction: .credit, bankCategory: "CORRECTION"),
            tx("Salary", 90_000, date(3, 3), direction: .credit, bankCategory: "CREDIT"),
            tx("Shared", 500, date(3, 4), direction: .credit, excluded: true), tx("Boots", 1_000, date(3, 5)),
        ])
        XCTAssertEqual(refunds, Refunds(count: 2, totalMinor: 1_250))
    }

    func testYearAveragePerMonth() {
        let year = YearSoFar(year: 2024, totalMinor: 90_000, byCategory: [], lastYearSameStretchMinor: nil)
        XCTAssertEqual(year.averagePerMonthMinor(now: date(3, 10), calendar: calendar), 30_000, "January to March")
        XCTAssertNil(year.averagePerMonthMinor(now: date(1, 10, year: 2025), calendar: calendar), "Another year")
    }

    func testYearlyPriceRises() {
        func payment(_ cadence: RecurringPayment.Cadence, _ amount: Int, previous: Int?) -> RecurringPayment {
            RecurringPayment(merchant: "\(cadence)", category: .subscriptions, cadence: cadence, amountMinor: amount, occurrences: 3,
                             lastPaid: date(3, 1), nextExpected: date(4, 1), previousAmountMinor: previous)
        }
        let payments = [payment(.monthly, 1_199, previous: 1_099), payment(.yearly, 9_000, previous: 8_000),
                        payment(.weekly, 500, previous: 600), payment(.monthly, 700, previous: nil)]
        XCTAssertEqual(RecurringPaymentDetector.yearlyPriceRiseMinor(payments), 1_200 + 1_000, "Price drops don't count")
    }

    func testBudgetsCSV() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let march = utc.date(from: DateComponents(year: 2024, month: 3, day: 1))!
        let csv = CSVExport.budgets([BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 5_050),
                                     BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 1_200)],
                                    month: march, calendar: utc)
        XCTAssertEqual(csv, [
            "Month,Category,Budget,Spent,Left",
            "2024-03,\(SpendCategory.groceries.displayName),200.00,50.50,149.50",
            "2024-03,\(SpendCategory.coffee.displayName),10.00,12.00,-2.00",
        ].joined(separator: "\r\n") + "\r\n")
    }

    func testRecentDaysAreOptionalInOlderSnapshots() throws {
        let snapshot = WidgetSnapshot(day: date(3, 1, 0), generatedAt: date(3, 1), totalSpentMinor: 0, transactionCount: 0, latest: [],
                                      hasBankConnection: true, needsReconnect: false)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        json.removeValue(forKey: "recentDays")
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(decoded.recentDays)

        var withDays = snapshot
        withDays.recentDays = WidgetSnapshot.RecentDays(day: date(3, 1, 0), yesterdayMinor: 1_000, typicalDayMinor: 900)
        XCTAssertTrue(withDays.widgetLooksTheSame(as: snapshot), "Only Siri and the daily summary read it")
        XCTAssertFalse(withDays.hasSameContent(as: snapshot))
    }
}
