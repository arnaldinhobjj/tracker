@testable import SharedModels
import XCTest

final class SpendingPatternsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2024) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE",
                    id: String = UUID().uuidString) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: false)
    }

    func testAverageDaysBetweenPayments() {
        let payments = [tx("Gym", 3_000, date(1, 5)), tx("Gym", 3_000, date(2, 5)), tx("Gym", 3_000, date(3, 3)),
                        tx("Gym", 3_000, date(2, 10), direction: .credit)]
        XCTAssertEqual(SpendingInsights.averageDaysBetweenPayments(payments), 29, "58 days over two gaps; the refund doesn't count")
        XCTAssertEqual(SpendingInsights.averageDaysBetweenPayments([tx("Pret", 400, date(3, 1, 8)), tx("Pret", 400, date(3, 1, 13))]), 1,
                       "Never less than a day")
        XCTAssertNil(SpendingInsights.averageDaysBetweenPayments([tx("Gym", 3_000, date(1, 5))]))
    }

    func testMonthRange() throws {
        let months = [MonthlySpend(month: date(1, 1, 0), amountMinor: 50_000), MonthlySpend(month: date(2, 1, 0), amountMinor: 80_000),
                      MonthlySpend(month: date(3, 1, 0), amountMinor: 30_000), MonthlySpend(month: date(4, 1, 0), amountMinor: 0),
                      MonthlySpend(month: date(5, 1, 0), amountMinor: 99_000)]
        let range = try XCTUnwrap(SpendingInsights.monthRange(months, excluding: date(5, 1, 0)))
        XCTAssertEqual(range.highest.month, date(2, 1, 0))
        XCTAssertEqual(range.lowest.month, date(3, 1, 0), "A month with nothing isn't the lowest: DayLedger may not have it")
        XCTAssertNil(SpendingInsights.monthRange(Array(months.prefix(1))))
    }

    func testNextRegularPayment() {
        func payment(_ merchant: String, _ next: Date) -> RecurringPayment {
            RecurringPayment(merchant: merchant, category: .subscriptions, cadence: .monthly, amountMinor: 999, occurrences: 2,
                             lastPaid: next.addingTimeInterval(-30 * 86_400), nextExpected: next)
        }
        let payments = [payment("Later", date(3, 20)), payment("Overdue", date(3, 1)), payment("Today", date(3, 10, 0))]
        XCTAssertEqual(RecurringPaymentDetector.next(payments, now: date(3, 10, 15), calendar: calendar)?.merchant, "Today")
        XCTAssertNil(RecurringPaymentDetector.next([payment("Overdue", date(3, 1))], now: date(3, 10), calendar: calendar))
    }

    func testChangeFromThePreviousPayment() {
        let this = tx("Pret", 450, date(3, 10), id: "this")
        let history = SpendingInsights.merchantHistory(of: this, others: [tx("Pret", 400, date(3, 5)), tx("Pret", 900, date(3, 1))])
        XCTAssertEqual(history.previousAmountMinor, 400)
        XCTAssertEqual(history.changeFromPreviousMinor(this.amountMinor), 50)
        XCTAssertNil(SpendingInsights.merchantHistory(of: this, others: []).changeFromPreviousMinor(450))
    }

    func testByCategoryRawAndYearlySummaryCSV() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func day(_ year: Int, _ month: Int) -> Date { utc.date(from: DateComponents(year: year, month: month, day: 10, hour: 12))! }
        let transactions = [tx("A", 1_000, day(2023, 12), .groceries), tx("B", 2_500, day(2024, 1), .coffee),
                            tx("C", 500, day(2024, 2), .groceries), tx("Refund", 500, day(2024, 3), .groceries, direction: .credit)]
        XCTAssertEqual(SpendingInsights.byCategoryRaw(Array(transactions.dropFirst())), [SpendCategory.coffee.rawValue: 2_500])
        XCTAssertEqual(CSVExport.yearlySummary(transactions, calendar: utc), [
            "Year,Category,Spent",
            "2023,\(SpendCategory.groceries.displayName),10.00",
            "2023,All categories,10.00",
            "2024,\(SpendCategory.coffee.displayName),25.00",
            "2024,All categories,25.00",
        ].joined(separator: "\r\n") + "\r\n")
    }

    func testMonthTotalByCategoryIsOptional() throws {
        let old = try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: Data(#"{"month":0,"spentMinor":5}"#.utf8))
        XCTAssertNil(old.byCategory)
        let new = WidgetSnapshot.MonthTotal(month: date(3, 1, 0), spentMinor: 5, byCategory: ["coffee": 5])
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: JSONEncoder().encode(new)), new)
    }
}
