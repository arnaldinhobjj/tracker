@testable import SharedModels
import XCTest

final class SpendingSignalsTests: XCTestCase {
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
                    isPending: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: isPending)
    }

    func testSameMonthLastYear() {
        let march = SpendingInsights.month(containing: date(3, 10), calendar: calendar)
        let lastYear = [tx("Tesco", 1_000, date(3, 2, year: 2023)), tx("Tesco", 2_000, date(3, 9, year: 2023)),
                        tx("Tesco", 4_000, date(3, 20, year: 2023)), tx("Tesco", 8_000, date(2, 20, year: 2023))]
        XCTAssertEqual(SpendingInsights.sameMonthLastYearMinor(lastYear, month: march, firstDays: 10, earliest: date(1, 1, year: 2023),
                                                               calendar: calendar), 3_000, "The first ten days of March 2023")
        XCTAssertEqual(SpendingInsights.sameMonthLastYearMinor(lastYear, month: march, firstDays: nil, earliest: date(1, 1, year: 2023),
                                                               calendar: calendar), 7_000, "All of March 2023, not February")
        XCTAssertEqual(SpendingInsights.sameMonthLastYearMinor(lastYear, month: march, firstDays: nil, earliest: date(3, 1, 9, year: 2023),
                                                               calendar: calendar), 7_000, "History starting during the month's first day still covers it")
        XCTAssertNil(SpendingInsights.sameMonthLastYearMinor(lastYear, month: march, firstDays: nil, earliest: date(3, 2, year: 2023),
                                                             calendar: calendar), "History starting after the month began")
        XCTAssertNil(SpendingInsights.sameMonthLastYearMinor(lastYear, month: march, firstDays: nil, earliest: nil, calendar: calendar))
    }

    func testPendingSpendAndMerchantCount() {
        let transactions = [tx("Tesco", 1_000, date(3, 1), isPending: true), tx("TESCO", 500, date(3, 2)),
                            tx("Pret", 400, date(3, 3), isPending: true),
                            tx("Zara", 3_000, date(3, 4), direction: .credit, isPending: true),
                            tx("Savings", 9_000, date(3, 5), .transfer, bankCategory: "TRANSFER", isPending: true)]
        XCTAssertEqual(SpendingInsights.pendingSpendMinor(transactions), 1_400, "Refunds and transfers aren't spending")
        XCTAssertEqual(SpendingInsights.merchantCount(transactions), 2, "Tesco in any case is one merchant; Zara was only a refund")
        XCTAssertEqual(SpendingInsights.merchantCount([]), 0)
    }

    func testHighestMonth() {
        let months = [MonthlySpend(month: date(1, 1, 0), amountMinor: 5_000), MonthlySpend(month: date(2, 1, 0), amountMinor: 9_000),
                      MonthlySpend(month: date(3, 1, 0), amountMinor: 0)]
        XCTAssertEqual(SpendingInsights.highestMonth(months)?.month, date(2, 1, 0))
        XCTAssertNil(SpendingInsights.highestMonth([MonthlySpend(month: date(1, 1, 0), amountMinor: 5_000)]), "Nothing to compare with")
        XCTAssertNil(SpendingInsights.highestMonth([MonthlySpend(month: date(1, 1, 0), amountMinor: 5_000),
                                                    MonthlySpend(month: date(2, 1, 0), amountMinor: 5_000)]), "Every month the same")
    }

    func testProjectedAgainstBudgets() {
        // April 2024 has no clock change in London: halfway through is exactly 15 of 30 days.
        let april = SpendingInsights.month(containing: date(4, 10), calendar: calendar)
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 10_000),
                        BudgetStatus(category: .shopping, limitMinor: 5_000, spentMinor: 5_000),
                        BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: -500)]
        XCTAssertEqual(BudgetCalculator.projectedAgainstBudgetsMinor(statuses, month: april, now: date(4, 16, 0)), 4_000,
                       "15,000 spent heads for 30,000 against 26,000 of budgets; a refunded category counts as nothing")
        XCTAssertNil(BudgetCalculator.projectedAgainstBudgetsMinor(statuses, month: april, now: date(4, 3)), "Too early to say")
        XCTAssertNil(BudgetCalculator.projectedAgainstBudgetsMinor([], month: april, now: date(4, 16, 0)))
    }

    func testBudgetsLeftPerDay() {
        let april = SpendingInsights.month(containing: date(4, 10), calendar: calendar)
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 10_000),
                        BudgetStatus(category: .shopping, limitMinor: 5_000, spentMinor: 5_000)]
        XCTAssertEqual(BudgetCalculator.leftPerDayMinor(statuses, month: april, now: date(4, 21), calendar: calendar), 1_000,
                       "10,000 left over the 10 days from the 21st")
        XCTAssertNil(BudgetCalculator.leftPerDayMinor([BudgetStatus(category: .groceries, limitMinor: 1_000, spentMinor: 2_000)],
                                                      month: april, now: date(4, 21), calendar: calendar), "Nothing left")
        XCTAssertNil(BudgetCalculator.leftPerDayMinor([], month: april, now: date(4, 21), calendar: calendar))
    }

    func testRegularPaymentsThatMayHaveStopped() {
        func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, lastPaid: Date, next: Date) -> RecurringPayment {
            RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: 999, occurrences: 3,
                             lastPaid: lastPaid, nextExpected: next)
        }
        let payments = [payment("Gym", .monthly, lastPaid: date(3, 1), next: date(4, 1)),
                        payment("Netflix", .monthly, lastPaid: date(3, 20), next: date(4, 20)),
                        payment("Veg box", .weekly, lastPaid: date(4, 1), next: date(4, 8)),
                        payment("Insurance", .yearly, lastPaid: date(1, 5), next: date(1, 5, year: 2025))]
        let overdue = RecurringPaymentDetector.mayHaveStopped(payments, now: date(4, 10), calendar: calendar)
        XCTAssertEqual(overdue.map(\.merchant), ["Gym", "Veg box"], "40 days since a monthly one, 9 since a weekly one")
    }

    func testRegularPaymentsCSV() {
        let payments = [
            RecurringPayment(merchant: "Spotify", category: .subscriptions, cadence: .monthly, amountMinor: 1_199, occurrences: 4,
                             lastPaid: date(3, 20), nextExpected: date(4, 20)),
            RecurringPayment(merchant: "=Gym, Central", category: .health, cadence: .weekly, amountMinor: 500, occurrences: 6,
                             lastPaid: date(4, 1), nextExpected: date(4, 8)),
        ]
        let csv = CSVExport.recurringPayments(payments, timeZone: calendar.timeZone)
        XCTAssertEqual(csv, """
        Merchant,Category,Every,Amount,Last paid,Next expected,Yearly cost,Payments seen\r
        "'=Gym, Central",Health & fitness,week,5.00,2024-04-01,2024-04-08,260.00,6\r
        Spotify,Subscriptions,month,11.99,2024-03-20,2024-04-20,143.88,4\r

        """)
    }

    func testMonthTotalBiggestPurchaseIsOptional() throws {
        let total = WidgetSnapshot.MonthTotal(month: date(3, 1, 0), spentMinor: 10_000, biggestPurchaseMerchant: "Currys",
                                              biggestPurchaseMinor: 6_000, biggestPurchaseDate: date(3, 4))
        XCTAssertEqual(total.biggestPurchase, WidgetSnapshot.MonthTotal.BiggestPurchase(merchant: "Currys", amountMinor: 6_000, date: date(3, 4)))
        let decoded = try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: JSONEncoder().encode(total))
        XCTAssertEqual(decoded, total)

        // A snapshot written before the biggest purchase was included.
        let old = try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: Data(#"{"month":0,"spentMinor":500}"#.utf8))
        XCTAssertNil(old.biggestPurchase)
        XCTAssertEqual(old.spentMinor, 500)
    }
}
