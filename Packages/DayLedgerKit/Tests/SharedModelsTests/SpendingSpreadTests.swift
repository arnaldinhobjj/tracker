@testable import SharedModels
import XCTest

final class SpendingSpreadTests: XCTestCase {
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

    private func day(_ day: Int, _ pence: Int) -> DailySpend {
        DailySpend(day: calendar.startOfDay(for: date(4, day)), amountMinor: pence)
    }

    func testSpendingDays() {
        let daily = [day(1, 0), day(2, 500), day(3, 0), day(4, 1_200), day(5, 300), day(6, 0)]
        let result = SpendingInsights.spendingDays(daily, since: date(4, 2), through: date(4, 5, 9), calendar: calendar)
        XCTAssertEqual(result?.days, 3)
        XCTAssertEqual(result?.of, 4, "2–5 April: before the first day is unknown, after today hasn't happened")
        XCTAssertEqual(SpendingInsights.spendingDays(daily, since: date(4, 1), through: nil, calendar: calendar)?.of, 6)
        XCTAssertNil(SpendingInsights.spendingDays(daily, since: date(5, 1), through: nil, calendar: calendar))
    }

    func testOutsideRegular() {
        let regular = [RecurringPayment(merchant: "Netflix", category: .subscriptions, cadence: .monthly, amountMinor: 1_099,
                                        occurrences: 3, lastPaid: date(4, 1), nextExpected: date(5, 1))]
        let transactions = [tx("NETFLIX", 1_099, date(4, 1), .subscriptions), tx("Tesco", 3_000, date(4, 2), .groceries),
                            tx("Tesco", 500, date(4, 3), .groceries, direction: .credit)]
        XCTAssertEqual(SpendingInsights.outsideRegularMinor(transactions, regular: regular), 2_500)
        XCTAssertEqual(SpendingInsights.outsideRegularMinor(transactions, regular: []), 3_599)
    }

    func testMostOver() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 32_000),
                        BudgetStatus(category: .eatingOut, limitMinor: 10_000, spentMinor: 15_000),
                        BudgetStatus(category: .shopping, limitMinor: 5_000, spentMinor: 1_000)]
        XCTAssertEqual(BudgetCalculator.mostOver(statuses)?.category, .eatingOut, "£50 over beats £20")
        XCTAssertNil(BudgetCalculator.mostOver(Array(statuses.suffix(2))), "Only one over")
    }

    func testIncomeCSV() {
        let transactions = [tx("Salary", 200_000, date(4, 25), .income, direction: .credit), tx("Tesco", 2_000, date(4, 2)),
                            tx("Refund", 1_000, date(4, 3), direction: .credit),
                            tx("Bonus", 50_000, date(4, 10), .income, direction: .credit),
                            tx("Shared", 3_000, date(4, 11), .income, direction: .credit, excluded: true)]
        XCTAssertEqual(CSVExport.income(transactions, timeZone: calendar.timeZone), """
        Date,Description,Amount,Currency\r
        2024-04-10,Bonus,500.00,GBP\r
        2024-04-25,Salary,2000.00,GBP\r

        """)
    }
}
