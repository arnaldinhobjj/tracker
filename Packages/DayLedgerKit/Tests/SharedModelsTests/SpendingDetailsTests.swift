@testable import SharedModels
import XCTest

final class SpendingDetailsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, hasTime: Bool = true) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: hasTime,
                        isPending: false)
    }

    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, next: Date) -> RecurringPayment {
        RecurringPayment(merchant: merchant, category: .bills, cadence: cadence, amountMinor: 1_000, occurrences: 3,
                         lastPaid: date(3, 1), nextExpected: next)
    }

    func testAveragePurchase() {
        XCTAssertEqual(SpendingInsights.averagePurchaseMinor([tx("A", 1_000, date(4, 1)), tx("B", 2_000, date(4, 2)),
                                                              tx("Back", 600, date(4, 3), direction: .credit)]), 1_200,
                       "£24 net over two purchases")
        XCTAssertNil(SpendingInsights.averagePurchaseMinor([]))
        XCTAssertNil(SpendingInsights.averagePurchaseMinor([tx("A", 500, date(4, 1)), tx("Back", 600, date(4, 3), direction: .credit)]))
    }

    func testUsualTimeOfDay() {
        let mornings = [tx("Pret", 400, date(4, 1, 8)), tx("Pret", 400, date(4, 2, 9)), tx("Pret", 400, date(4, 3, 18))]
        XCTAssertEqual(SpendingInsights.usualTimeOfDay(mornings, calendar: calendar), .morning)
        XCTAssertNil(SpendingInsights.usualTimeOfDay(Array(mornings.prefix(2)), calendar: calendar), "Too few")
        XCTAssertNil(SpendingInsights.usualTimeOfDay(Array(mornings.prefix(1)) + [tx("Pret", 400, date(4, 3, 18)),
                                                                                  tx("Pret", 400, date(4, 4, 13)),
                                                                                  tx("Pret", 400, date(4, 5, 23))], calendar: calendar),
                     "No part has half")
        XCTAssertNil(SpendingInsights.usualTimeOfDay([tx("A", 1, date(4, 1), hasTime: false), tx("A", 1, date(4, 2), hasTime: false),
                                                      tx("A", 1, date(4, 3), hasTime: false)], calendar: calendar), "No times")
    }

    func testBudgetedShare() {
        let spending = [CategorySpend(category: .groceries, amountMinor: 30_000), CategorySpend(category: .eatingOut, amountMinor: 10_000),
                        CategorySpend(category: .transfer, amountMinor: 90_000)]
        XCTAssertEqual(BudgetCalculator.budgetedSharePercent(budgets: [.groceries: 25_000], spending: spending), 75,
                       "Transfers never count")
        XCTAssertNil(BudgetCalculator.budgetedSharePercent(budgets: [:], spending: spending))
        XCTAssertNil(BudgetCalculator.budgetedSharePercent(budgets: [.groceries: 25_000], spending: []))
    }

    func testBusiestDayOfMonth() {
        let payments = [payment("Rent", .monthly, next: date(5, 1)), payment("Phone", .monthly, next: date(5, 1)),
                        payment("Gym", .monthly, next: date(4, 15)), payment("Paper", .weekly, next: date(4, 15)),
                        payment("Domain", .yearly, next: date(4, 15))]
        let busiest = RecurringPaymentDetector.busiestDayOfMonth(payments, calendar: calendar)
        XCTAssertEqual(busiest?.day, 1)
        XCTAssertEqual(busiest?.count, 2, "Only monthly payments count")
        XCTAssertNil(RecurringPaymentDetector.busiestDayOfMonth(Array(payments.prefix(1)) + [payments[2]], calendar: calendar),
                     "One each")
    }

    func testCategoryTotalsCSV() {
        let transactions = [tx("Tesco", 3_000, date(4, 1), .groceries), tx("Aldi", 2_000, date(4, 2), .groceries),
                            tx("Pret", 400, date(4, 1), .coffee), tx("Back", 400, date(4, 3), .coffee, direction: .credit),
                            tx("Ikea", 6_000, date(4, 4), .home)]
        XCTAssertEqual(CSVExport.categoryTotals(transactions), """
        Category,Spent,Purchases\r
        Home,60.00,1\r
        Groceries,50.00,2\r

        """, "Coffee nets to nothing")
    }
}
