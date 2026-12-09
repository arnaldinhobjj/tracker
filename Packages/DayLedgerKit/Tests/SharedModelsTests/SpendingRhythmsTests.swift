@testable import SharedModels
import XCTest

final class SpendingRhythmsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour, minute: minute))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE", hasTime: Bool = true,
                    excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: hasTime,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, _ pence: Int) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: pence, occurrences: 3,
                         lastPaid: date(4, 1), nextExpected: date(5, 1))
    }

    func testFirstPurchase() {
        let transactions = [tx("No time", 500, date(4, 2, 0), hasTime: false), tx("Lunch", 900, date(4, 2, 13)),
                            tx("Pret", 400, date(4, 2, 8, 10)), tx("Refund", 300, date(4, 2, 7), direction: .credit),
                            tx("Pot", 1_000, date(4, 2, 6), .transfer)]
        XCTAssertEqual(SpendingInsights.firstPurchase(transactions)?.merchant, "Pret",
                       "Untimed payments, refunds and transfers are left out")
        XCTAssertNil(SpendingInsights.firstPurchase([tx("No time", 500, date(4, 2), hasTime: false)]))
    }

    func testPurchaseCountAndChange() {
        XCTAssertEqual(SpendingInsights.purchaseCount([tx("A", 100, date(4, 1)), tx("B", 100, date(4, 1), direction: .credit),
                                                       tx("C", 100, date(4, 1), excluded: true)]), 1)
        XCTAssertEqual(SpendingInsights.changeMinor(current: 12_000, previous: 10_000), 2_000)
        XCTAssertEqual(SpendingInsights.changeMinor(current: 8_000, previous: 10_000), -2_000)
        XCTAssertNil(SpendingInsights.changeMinor(current: 10_050, previous: 10_000), "Under £1")
        XCTAssertNil(SpendingInsights.changeMinor(current: 5_000, previous: 0), "Nothing to compare with")
        XCTAssertEqual(SpendingInsights.changeMinor(current: 12, previous: 10, minimum: 1), 2)
        XCTAssertNil(SpendingInsights.changeMinor(current: 10, previous: 10, minimum: 1))
    }

    func testMonthsWithSpending() {
        let months = [(start: date(1, 1, 0), amountMinor: 0), (start: date(2, 1, 0), amountMinor: 500),
                      (start: date(3, 1, 0), amountMinor: 0), (start: date(4, 1, 0), amountMinor: 900)]
        XCTAssertEqual(SpendingInsights.monthsWithSpending(months, firstKnown: date(2, 14), calendar: calendar),
                       MonthsWithSpending(count: 2, of: 3), "January is before the first transaction")
        XCTAssertNil(SpendingInsights.monthsWithSpending(months, firstKnown: nil, calendar: calendar))
        XCTAssertNil(SpendingInsights.monthsWithSpending(months, firstKnown: date(5, 2), calendar: calendar))
    }

    func testLongestGap() {
        let transactions = [tx("A", 100, date(4, 1)), tx("A", 100, date(4, 1, 18)), tx("A", 100, date(4, 5)),
                            tx("A", 100, date(4, 25)), tx("Back", 100, date(4, 28), direction: .credit)]
        XCTAssertEqual(SpendingInsights.longestGapDays(transactions, calendar: calendar), 20)
        XCTAssertNil(SpendingInsights.longestGapDays([tx("A", 100, date(4, 1)), tx("A", 100, date(4, 1, 18))], calendar: calendar),
                     "One day only")
    }

    func testBudgetsUnder() {
        XCTAssertEqual(BudgetCalculator.underCount([BudgetStatus(category: .groceries, limitMinor: 100, spentMinor: 50),
                                                    BudgetStatus(category: .coffee, limitMinor: 100, spentMinor: 100),
                                                    BudgetStatus(category: .eatingOut, limitMinor: 100, spentMinor: 101)]), 2,
                       "Exactly at the limit is not over")
    }

    func testMostExpensiveRegularPayment() {
        // £10 a week is £520 a year; £30 a month £360; £400 a year.
        let payments = [payment("Gym", .weekly, 1_000), payment("Phone", .monthly, 3_000), payment("Insurance", .yearly, 40_000)]
        XCTAssertEqual(RecurringPaymentDetector.mostExpensive(payments)?.merchant, "Gym")
        XCTAssertNil(RecurringPaymentDetector.mostExpensive(Array(payments.prefix(1))))
    }

    func testRefundsCSV() {
        let transactions = [tx("Currys", 6_000, date(4, 3), direction: .credit), tx("Tesco", 2_000, date(4, 2)),
                            tx("Salary", 200_000, date(4, 1), .income, direction: .credit, bankCategory: "CREDIT"),
                            tx("Next", 1_500, date(4, 1), direction: .credit, excluded: true)]
        XCTAssertEqual(CSVExport.refunds(transactions, timeZone: calendar.timeZone), """
        Date,Merchant,Amount,Currency,Category\r
        2024-04-03,Currys,60.00,GBP,Shopping\r

        """)
    }
}
