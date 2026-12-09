@testable import SharedModels
import XCTest

final class SpendingVarietyTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, _ pence: Int) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: pence, occurrences: 3,
                         lastPaid: date(4, 1), nextExpected: date(5, 1))
    }

    func testMostLeft() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 10_000),
                        BudgetStatus(category: .eatingOut, limitMinor: 10_000, spentMinor: 2_000),
                        BudgetStatus(category: .shopping, limitMinor: 5_000, spentMinor: 9_000)]
        XCTAssertEqual(BudgetCalculator.mostLeft(statuses)?.category, .groceries)
        XCTAssertNil(BudgetCalculator.mostLeft(Array(statuses.prefix(1))), "One budget")
        XCTAssertNil(BudgetCalculator.mostLeft([statuses[2], BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 1_000)]),
                     "Nothing left in any")
    }

    func testCheapest() {
        let payments = [payment("Netflix", .monthly, 1_000), payment("Paper", .weekly, 300), payment("Domain", .yearly, 5_000)]
        XCTAssertEqual(RecurringPaymentDetector.cheapest(payments)?.merchant, "Domain", "£50 a year")
        XCTAssertNil(RecurringPaymentDetector.cheapest(Array(payments.prefix(1))))
    }

    func testCashWithdrawalsCSV() {
        let transactions = [tx("ATM High St", 5_000, date(4, 3), .cash), tx("ATM Station", 2_000, date(4, 1), .cash),
                            tx("Tesco", 2_000, date(4, 2), .groceries), tx("ATM Shared", 1_000, date(4, 4), .cash, excluded: true)]
        XCTAssertEqual(CSVExport.cashWithdrawals(transactions, timeZone: calendar.timeZone), """
        Date,Description,Amount,Currency\r
        2024-04-01,ATM Station,20.00,GBP\r
        2024-04-03,ATM High St,50.00,GBP\r

        """)
    }
}
