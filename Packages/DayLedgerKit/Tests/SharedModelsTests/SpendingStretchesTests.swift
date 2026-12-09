@testable import SharedModels
import XCTest

final class SpendingStretchesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE",
                    excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: 1_000, occurrences: 3,
                         lastPaid: date(4, 1), nextExpected: date(5, 1))
    }

    func testBiggestRefund() {
        let transactions = [tx("Currys", 6_000, date(4, 3), direction: .credit), tx("Next", 1_500, date(4, 4), direction: .credit),
                            tx("Salary", 200_000, date(4, 1), .income, direction: .credit, bankCategory: "CREDIT"),
                            tx("Big", 9_000, date(4, 5), direction: .credit, excluded: true), tx("Tesco", 9_999, date(4, 2))]
        XCTAssertEqual(SpendingInsights.biggestRefund(transactions)?.merchant, "Currys",
                       "Income, excluded credits and payments aren't refunds")
        XCTAssertNil(SpendingInsights.biggestRefund([tx("Tesco", 9_999, date(4, 2))]))
    }

    func testSevenDays() {
        // Wednesday 17 April: this stretch is 11–17 April, the one before 4–10 April.
        let now = date(4, 17, 18)
        let transactions = [tx("A", 2_000, date(4, 11, 0)), tx("B", 1_000, date(4, 17, 9)), tx("Later", 5_000, date(4, 17, 20)),
                            tx("C", 4_000, date(4, 4, 0)), tx("D", 500, date(4, 10, 23)), tx("Too early", 7_000, date(4, 3))]
        XCTAssertEqual(SpendingInsights.sevenDays(transactions, now: now, firstDay: date(4, 1), calendar: calendar),
                       SevenDays(thisMinor: 3_000, previousMinor: 4_500))
        XCTAssertEqual(SpendingInsights.sevenDays(transactions, now: now, firstDay: date(4, 4, 15), calendar: calendar)?.changeMinor, -1_500,
                       "History from the first day of the earlier stretch is enough")
        XCTAssertNil(SpendingInsights.sevenDays(transactions, now: now, firstDay: date(4, 5), calendar: calendar))
        XCTAssertNil(SpendingInsights.sevenDays(transactions, now: now, firstDay: nil, calendar: calendar))
    }

    func testFirstAndLatestPayment() {
        let payments = [tx("Netflix", 1_099, date(4, 1)), tx("Netflix", 899, date(1, 1)), tx("Netflix", 999, date(2, 1)),
                        tx("Refund", 500, date(4, 2), direction: .credit)]
        XCTAssertEqual(SpendingInsights.firstAndLatestPayment(payments),
                       FirstAndLatestPayment(firstMinor: 899, firstDate: date(1, 1), latestMinor: 1_099, latestDate: date(4, 1)))
        XCTAssertNil(SpendingInsights.firstAndLatestPayment([tx("Netflix", 899, date(1, 1)), tx("Netflix", 899, date(2, 1))]),
                     "Same amount")
        XCTAssertNil(SpendingInsights.firstAndLatestPayment([tx("Netflix", 899, date(1, 1))]))
    }

    func testWeekend() {
        // 6 and 7 April 2024 are a Saturday and Sunday.
        let transactions = [tx("Sat", 2_000, date(4, 6)), tx("Sun", 1_000, date(4, 7)), tx("Mon", 9_000, date(4, 8)),
                            tx("Back", 500, date(4, 7), direction: .credit)]
        XCTAssertEqual(SpendingInsights.weekendMinor(transactions, calendar: calendar), 2_500)
    }

    func testClosestToLimit() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 10_000, spentMinor: 9_000),
                        BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 950),
                        BudgetStatus(category: .eatingOut, limitMinor: 5_000, spentMinor: 6_000),
                        BudgetStatus(category: .travel, limitMinor: 5_000, spentMinor: 0)]
        XCTAssertEqual(BudgetCalculator.closestToLimit(statuses)?.category, .coffee, "Over budgets are left out")
        XCTAssertNil(BudgetCalculator.closestToLimit(Array(statuses.suffix(2))))
    }

    func testRegularPaymentCounts() {
        let payments = [payment("A", .monthly), payment("B", .yearly), payment("C", .monthly)]
        let counts = RecurringPaymentDetector.countsByCadence(payments)
        XCTAssertEqual(counts.map(\.cadence), [.monthly, .yearly])
        XCTAssertEqual(counts.map(\.count), [2, 1])
        XCTAssertEqual(RecurringPaymentDetector.totalMinor(payments), 3_000)
        XCTAssertTrue(RecurringPaymentDetector.countsByCadence([]).isEmpty)
    }

    func testDailyTotalsCSV() {
        let transactions = [tx("A", 1_000, date(4, 2, 9)), tx("B", 500, date(4, 2, 23)), tx("Back", 300, date(4, 1), direction: .credit),
                            tx("Pot", 9_000, date(4, 3), .transfer)]
        XCTAssertEqual(CSVExport.dailyTotals(transactions, calendar: calendar), """
        Date,Spent,Purchases\r
        2024-04-01,-3.00,0\r
        2024-04-02,15.00,2\r

        """, "A day with only a transfer is left out; 11pm stays on its day in London time")
    }
}
