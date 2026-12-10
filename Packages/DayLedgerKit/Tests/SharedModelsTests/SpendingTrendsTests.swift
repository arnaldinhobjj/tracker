@testable import SharedModels
import XCTest

final class SpendingTrendsTests: XCTestCase {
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

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, _ pence: Int, previous: Int?) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: pence, occurrences: 3,
                         lastPaid: date(4, 1), nextExpected: date(5, 1), previousAmountMinor: previous)
    }

    func testQuietCategories() {
        let current = [CategorySpend(category: .groceries, amountMinor: 5_000)]
        let previous: [SpendCategory: Int] = [.groceries: 4_000, .travel: 20_000, .coffee: 1_500, .health: 900]
        XCTAssertEqual(SpendingInsights.quietCategories(current: current, previous: previous), [.travel, .coffee],
                       "Under £10 before isn't worth mentioning")
        XCTAssertTrue(SpendingInsights.quietCategories(current: current, previous: [:]).isEmpty)
    }

    func testRisingMonths() {
        let months = [100, 0, 300, 400, 500].enumerated().map { MonthlySpend(month: date($0.offset + 1, 1, 0), amountMinor: $0.element) }
        XCTAssertEqual(SpendingInsights.risingMonths(months), 2, "A month with nothing before doesn't count as a rise")
        XCTAssertEqual(SpendingInsights.risingMonths(Array(months.prefix(4)) + [MonthlySpend(month: date(5, 1, 0), amountMinor: 350)]), 0)
        XCTAssertEqual(SpendingInsights.risingMonths([]), 0)
    }

    func testDaysSince() {
        XCTAssertEqual(SpendingInsights.daysSince(date(4, 1, 23), now: date(4, 13, 1), calendar: calendar), 12)
        XCTAssertEqual(SpendingInsights.daysSince(date(4, 13, 1), now: date(4, 13, 23), calendar: calendar), 0)
        XCTAssertEqual(SpendingInsights.daysSince(date(4, 14), now: date(4, 13), calendar: calendar), 0, "Never negative")
    }

    func testPriceCuts() {
        let payments = [payment("Phone", .monthly, 1_500, previous: 2_000), payment("Gym", .weekly, 900, previous: 1_000),
                        payment("Netflix", .monthly, 1_099, previous: 899), payment("Domain", .yearly, 1_000, previous: nil)]
        XCTAssertEqual(RecurringPaymentDetector.priceCuts(payments).map(\.merchant), ["Phone", "Gym"])
        XCTAssertEqual(RecurringPaymentDetector.yearlyPriceCutMinor(payments), 500 * 12 + 100 * 52)
        XCTAssertNil(payments[2].priceCutMinor, "A rise isn't a cut")
    }

    func testTotalOver() {
        XCTAssertEqual(BudgetCalculator.totalOverMinor([BudgetStatus(category: .groceries, limitMinor: 10_000, spentMinor: 12_500),
                                                        BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 1_100),
                                                        BudgetStatus(category: .travel, limitMinor: 5_000, spentMinor: 100)]), 2_600)
    }

    func testLargePaymentsCSV() {
        let transactions = [tx("Currys", 60_000, date(4, 3)), tx("Tesco", 2_000, date(4, 2)), tx("Ikea", 10_000, date(4, 1)),
                            tx("Rent", 90_000, date(4, 1), .transfer), tx("Refund", 50_000, date(4, 4), direction: .credit),
                            tx("Shared", 40_000, date(4, 5), excluded: true)]
        XCTAssertEqual(CSVExport.largePayments(transactions, minimumMinor: 10_000, timeZone: calendar.timeZone), """
        Date,Merchant,Amount,Currency,Category\r
        2024-04-01,Ikea,100.00,GBP,Shopping\r
        2024-04-03,Currys,600.00,GBP,Shopping\r

        """, "Transfers, refunds and excluded payments are left out")
    }
}
