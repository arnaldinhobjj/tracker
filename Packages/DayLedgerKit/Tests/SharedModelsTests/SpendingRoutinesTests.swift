@testable import SharedModels
import XCTest

final class SpendingRoutinesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, note: String? = nil, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, note: note, isExcludedFromSpending: excluded)
    }

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, next: Date) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: 5_000, occurrences: 2,
                         lastPaid: date(1, 1), nextExpected: next)
    }

    func testCashWithdrawals() {
        let transactions = [tx("ATM", 2_000, date(4, 2), .cash), tx("ATM", 3_000, date(4, 9), .cash),
                            tx("ATM", 1_000, date(4, 10), .cash, excluded: true), tx("Tesco", 5_000, date(4, 3), .groceries),
                            tx("Cash in", 4_000, date(4, 4), .cash, direction: .credit)]
        XCTAssertEqual(SpendingInsights.cashWithdrawals(transactions), CashWithdrawals(count: 2, totalMinor: 5_000),
                       "Excluded withdrawals, other categories and money in don't count")
        XCTAssertEqual(SpendingInsights.cashWithdrawals([]), CashWithdrawals(count: 0, totalMinor: 0))
    }

    func testLongestNoSpendRun() {
        let amounts = [500, 0, 0, 0, 300, 0, 0, -200, 100, 0]
        let daily = amounts.enumerated().map { DailySpend(day: calendar.startOfDay(for: date(4, $0.offset + 1)), amountMinor: $0.element) }
        XCTAssertEqual(SpendingInsights.longestNoSpendRun(daily, since: date(4, 1), before: nil, calendar: calendar), 3)
        XCTAssertEqual(SpendingInsights.longestNoSpendRun(daily, since: date(4, 6), before: nil, calendar: calendar), 3,
                       "A day with only a refund counts as no spend")
        XCTAssertEqual(SpendingInsights.longestNoSpendRun(daily, since: date(4, 3), before: date(4, 5), calendar: calendar), 2,
                       "Days before the first transaction and from today on aren't counted")
        XCTAssertEqual(SpendingInsights.longestNoSpendRun(Array(daily.prefix(1)), since: date(4, 1), before: nil, calendar: calendar), 0)
    }

    func testSharePercent() {
        XCTAssertEqual(SpendingInsights.sharePercent(2_500, of: 10_000), 25)
        XCTAssertEqual(SpendingInsights.sharePercent(1, of: 3), 33)
        XCTAssertNil(SpendingInsights.sharePercent(10_000, of: 10_000), "All of it")
        XCTAssertNil(SpendingInsights.sharePercent(0, of: 10_000))
        XCTAssertNil(SpendingInsights.sharePercent(500, of: 0))
    }

    func testAverageWeek() {
        // Monday 29 April 2024; the four weeks before start on Monday 1 April.
        let before = calendar.startOfDay(for: date(4, 29))
        let transactions = [tx("A", 10_000, date(4, 1, 0)), tx("B", 30_000, date(4, 28, 23)),
                            tx("Too early", 9_000, date(3, 31)), tx("Too late", 9_000, date(4, 29))]
        XCTAssertEqual(SpendingInsights.averageWeekMinor(transactions, weeks: 4, before: before, firstDay: date(4, 1, 9),
                                                         calendar: calendar), 10_000)
        XCTAssertNil(SpendingInsights.averageWeekMinor(transactions, weeks: 4, before: before, firstDay: date(4, 2),
                                                       calendar: calendar), "History doesn't cover all four weeks")
        XCTAssertNil(SpendingInsights.averageWeekMinor(transactions, weeks: 4, before: before, firstDay: nil, calendar: calendar))
    }

    func testNextPayday() {
        let pay = { (month: Int, day: Int) in self.tx("Employer", 200_000, self.date(month, day, 9), .income, direction: .credit) }
        // Gaps of 29 and 28 days: about 29 days after 28 March.
        let paydays = [pay(1, 31), pay(2, 29), pay(3, 28), tx("Small", 5_000, date(4, 5), .income, direction: .credit)]
        XCTAssertEqual(SpendingInsights.nextPayday(paydays, now: date(4, 10), calendar: calendar),
                       calendar.startOfDay(for: date(4, 26)))
        XCTAssertNil(SpendingInsights.nextPayday(paydays, now: date(5, 1), calendar: calendar), "Already past")
        XCTAssertNil(SpendingInsights.nextPayday([pay(3, 28)], now: date(4, 10), calendar: calendar), "One payday")
        XCTAssertNil(SpendingInsights.nextPayday([pay(3, 14), pay(3, 28)], now: date(4, 1), calendar: calendar), "Not monthly")
        XCTAssertEqual(SpendingInsights.nextPayday([pay(2, 29), pay(3, 28), pay(3, 28)], now: date(4, 1), calendar: calendar),
                       calendar.startOfDay(for: date(4, 25)), "Two credits on one day are one payday")
    }

    func testLargestUnbudgeted() {
        let spending = [CategorySpend(category: .groceries, amountMinor: 30_000), CategorySpend(category: .eatingOut, amountMinor: 8_000),
                        CategorySpend(category: .coffee, amountMinor: 2_000), CategorySpend(category: .transfer, amountMinor: 90_000)]
        XCTAssertEqual(BudgetCalculator.largestUnbudgeted(budgets: [.groceries: 25_000], spending: spending)?.category, .eatingOut,
                       "Budgeted categories and transfers are left out")
        XCTAssertNil(BudgetCalculator.largestUnbudgeted(budgets: [.groceries: 1, .eatingOut: 1, .coffee: 1], spending: spending))
    }

    func testYearlyRenewals() {
        let now = date(4, 10, 15)
        let payments = [payment("Domain", .yearly, next: date(5, 10, 0)), payment("Insurance", .yearly, next: date(4, 20)),
                        payment("Late", .yearly, next: date(5, 11)), payment("Gone", .yearly, next: date(4, 9)),
                        payment("Spotify", .monthly, next: date(4, 12))]
        XCTAssertEqual(RecurringPaymentDetector.yearlyRenewals(payments, now: now, calendar: calendar).map(\.merchant),
                       ["Insurance", "Domain"], "Yearly only, from today to 30 days ahead, soonest first")
    }

    func testNotesCSV() {
        let transactions = [tx("Currys", 6_000, date(4, 3), note: "Kettle, for the office"), tx("Tesco", 2_000, date(4, 2)),
                            tx("Blank", 100, date(4, 4), note: "  "), tx("Refund", 500, date(4, 1), direction: .credit, note: "Returned")]
        XCTAssertEqual(CSVExport.notes(transactions, timeZone: calendar.timeZone), """
        Date,Merchant,Amount,Currency,Category,Note\r
        2024-04-01,Refund,5.00,GBP,Shopping,Returned\r
        2024-04-03,Currys,-60.00,GBP,Shopping,"Kettle, for the office"\r

        """)
    }
}
