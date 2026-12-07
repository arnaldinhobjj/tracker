@testable import SharedModels
import XCTest

final class SpendingComparisonsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE",
                    excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    func testSavingsRate() {
        XCTAssertEqual(MoneyInAndOut(inMinor: 200_000, outMinor: 150_000).savingsRate ?? 0, 0.25, accuracy: 0.0001)
        XCTAssertEqual(MoneyInAndOut(inMinor: 100_000, outMinor: 150_000).savingsRate ?? 0, -0.5, accuracy: 0.0001)
        XCTAssertNil(MoneyInAndOut(inMinor: 0, outMinor: 150_000).savingsRate)
    }

    func testPaymentStats() {
        let stats = SpendingCalculator.paymentStats([
            tx("A", 1_000, date(3, 1)), tx("A", 2_001, date(3, 2)),
            tx("A", 9_999, date(3, 3), direction: .credit),
            tx("A", 50_000, date(3, 4), excluded: true),
        ])
        XCTAssertEqual(stats, PaymentStats(averageMinor: 1_501, largestMinor: 2_001), "Spending only; 1500.5 rounds up")
        XCTAssertNil(SpendingCalculator.paymentStats([]))
    }

    func testTypicalDayCountsOnlyKnownFullDays() {
        let today = date(3, 31, 15)
        let transactions = [tx("A", 3_000, date(3, 29)), tx("B", 1_500, date(3, 30)), tx("Today", 9_999, date(3, 31, 9))]
        // Thirty days asked for, but DayLedger only has history from 29 March: two full days.
        XCTAssertEqual(SpendingInsights.averageDailySpendMinor(transactions, days: 30, before: today, since: date(3, 29, 8),
                                                               calendar: calendar), 2_250)
        XCTAssertEqual(SpendingInsights.averageDailySpendMinor(transactions, days: 30, before: today, since: date(1, 1),
                                                               calendar: calendar), 150, "£45 over 30 days")
        XCTAssertNil(SpendingInsights.averageDailySpendMinor(transactions, days: 30, before: today, since: date(3, 31, 8),
                                                             calendar: calendar), "Only today so far")
        XCTAssertNil(SpendingInsights.averageDailySpendMinor(transactions, days: 30, before: today, since: nil, calendar: calendar))
    }

    func testSameTimeLastWeek() {
        let now = date(3, 14, 13)
        let transactions = [tx("Morning", 500, date(3, 7, 9)), tx("Evening", 2_000, date(3, 7, 19)), tx("Day before", 700, date(3, 6))]
        XCTAssertEqual(SpendingInsights.sameTimeLastWeekMinor(transactions, now: now, since: date(1, 1), calendar: calendar), 500)
        XCTAssertNil(SpendingInsights.sameTimeLastWeekMinor(transactions, now: now, since: date(3, 7, 9), calendar: calendar),
                     "History starts partway through that day")
    }

    func testAveragePerDay() {
        let march = SpendingInsights.month(containing: date(3, 15), calendar: calendar)
        XCTAssertEqual(SpendingInsights.averagePerDayMinor(totalMinor: 10_000, month: march, now: date(3, 4, 18), calendar: calendar),
                       2_500, "1 to 4 March")
        XCTAssertEqual(SpendingInsights.averagePerDayMinor(totalMinor: 31_000, month: march, now: date(5, 1), calendar: calendar),
                       1_000, "A past month: all 31 days")
        XCTAssertNil(SpendingInsights.averagePerDayMinor(totalMinor: 100, month: march, now: date(2, 1), calendar: calendar))
    }

    func testUnbudgetedSpending() {
        let spending = [CategorySpend(category: .groceries, amountMinor: 10_000), CategorySpend(category: .coffee, amountMinor: 800),
                        CategorySpend(category: .eatingOut, amountMinor: 2_500)]
        XCTAssertEqual(BudgetCalculator.unbudgetedSpendMinor(budgets: [.groceries: 20_000], spending: spending), 3_300)
        XCTAssertEqual(BudgetCalculator.unbudgetedSpendMinor(budgets: [:], spending: spending), 13_300)
    }

    func testRegularPaymentsStillToComeThisMonth() {
        func payment(_ merchant: String, _ next: Date) -> RecurringPayment {
            RecurringPayment(merchant: merchant, category: .subscriptions, cadence: .monthly, amountMinor: 1_000, occurrences: 2,
                             lastPaid: next.addingTimeInterval(-30 * 86_400), nextExpected: next)
        }
        let now = date(3, 20, 15)
        let due = RecurringPaymentDetector.stillToComeThisMonth(
            [payment("Next month", date(4, 1, 0)), payment("Today", date(3, 20, 0)), payment("Overdue", date(3, 19, 0)),
             payment("End of month", date(3, 31, 0))], now: now, calendar: calendar)
        XCTAssertEqual(due.map(\.merchant), ["Today", "End of month"])
    }

    func testMonthlySummaryCSV() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        func day(_ month: Int, _ day: Int) -> Date { utc.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))! }
        let csv = CSVExport.monthlySummary([
            tx("A", 1_250, day(2, 3), .groceries),
            tx("B", 4_000, day(2, 10), .eatingOut),
            tx("C", 500, day(3, 1), .coffee),
            tx("Refund", 500, day(3, 2), .shopping, direction: .credit),
            tx("Salary", 200_000, day(3, 5), .income, direction: .credit, bankCategory: "CREDIT"),
        ], calendar: utc)
        XCTAssertEqual(csv, [
            "Month,Category,Spent",
            "2024-02,\(SpendCategory.eatingOut.displayName),40.00",
            "2024-02,\(SpendCategory.groceries.displayName),12.50",
            "2024-02,All categories,52.50",
            "2024-03,\(SpendCategory.coffee.displayName),5.00",
            "2024-03,All categories,5.00",
        ].joined(separator: "\r\n") + "\r\n")
    }
}
