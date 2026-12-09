@testable import SharedModels
import XCTest

final class SpendingWeeksTests: XCTestCase {
    /// Weeks start on Monday, as in the UK.
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false)
    }

    func testMostFrequentMerchant() {
        let month = [tx("Pret", 400, date(3, 1)), tx("Pret", 400, date(3, 2)), tx("Pret", 400, date(3, 3)),
                     tx("Tesco", 5_000, date(3, 4)), tx("Tesco", 5_000, date(3, 5)), tx("Zara", 20_000, date(3, 6))]
        XCTAssertEqual(SpendingInsights.mostFrequentMerchant(month)?.merchant, "Pret")
        XCTAssertEqual(SpendingInsights.mostFrequentMerchant(month)?.paymentCount, 3)
        let tie = [tx("Costa", 500, date(3, 1)), tx("Costa", 500, date(3, 2)), tx("Boots", 900, date(3, 1)), tx("Boots", 900, date(3, 2))]
        XCTAssertEqual(SpendingInsights.mostFrequentMerchant(tie)?.merchant, "Boots", "Same count: more spending wins")
        XCTAssertNil(SpendingInsights.mostFrequentMerchant([tx("Zara", 20_000, date(3, 6))]), "Paid once isn't often")
    }

    func testBiggestCategoryRise() throws {
        let current = [CategorySpend(category: .groceries, amountMinor: 5_000), CategorySpend(category: .eatingOut, amountMinor: 3_000),
                       CategorySpend(category: .coffee, amountMinor: 800), CategorySpend(category: .shopping, amountMinor: 9_000)]
        let previous: [SpendCategory: Int] = [.groceries: 4_000, .eatingOut: 1_000, .coffee: 750]
        let rise = try XCTUnwrap(SpendingInsights.biggestCategoryRise(current: current, previous: previous))
        XCTAssertEqual(rise, CategoryChange(category: .eatingOut, currentMinor: 3_000, previousMinor: 1_000),
                       "Shopping had nothing before to compare with")
        XCTAssertEqual(rise.changeMinor, 2_000)
        XCTAssertNil(SpendingInsights.biggestCategoryRise(current: [CategorySpend(category: .coffee, amountMinor: 800)],
                                                          previous: [.coffee: 750]), "Under £1")
    }

    func testWeekToDate() {
        // Wednesday 13 March 2024 at noon; the week started on Monday the 11th.
        let transactions = [tx("Sunday", 9_000, date(3, 10)), tx("Monday", 1_000, date(3, 11)), tx("Morning", 500, date(3, 13, 8)),
                            tx("Evening", 700, date(3, 13, 20)), tx("Refund", 200, date(3, 12), direction: .credit)]
        XCTAssertEqual(SpendingInsights.weekToDateMinor(transactions, now: date(3, 13), calendar: calendar), 1_300,
                       "Monday and this morning, less the refund; not last Sunday or later today")
    }

    func testUnusedBudgets() {
        let statuses = [BudgetStatus(category: .travel, limitMinor: 5_000, spentMinor: 0),
                        BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: -100),
                        BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 500)]
        XCTAssertEqual(BudgetCalculator.unused(statuses).map(\.category), [.travel, .coffee])
    }

    func testWeekdaySummaryCSV() {
        let transactions = [tx("A", 1_000, date(3, 11)), tx("B", 3_000, date(3, 18)), tx("C", 500, date(3, 16), direction: .credit)]
        XCTAssertEqual(CSVExport.weekdaySummary(transactions, calendar: calendar), """
        Weekday,Spent,Payments,Average payment\r
        Monday,40.00,2,20.00\r
        Tuesday,0.00,0,\r
        Wednesday,0.00,0,\r
        Thursday,0.00,0,\r
        Friday,0.00,0,\r
        Saturday,-5.00,0,\r
        Sunday,0.00,0,\r

        """)
    }

    func testRecentDaysWeekIsOptional() throws {
        let days = WidgetSnapshot.RecentDays(day: date(3, 13, 0), yesterdayMinor: 100, typicalDayMinor: 900, thisWeekMinor: 1_300)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.RecentDays.self, from: JSONEncoder().encode(days)), days)
        let old = try JSONDecoder().decode(WidgetSnapshot.RecentDays.self, from: Data(#"{"day":0,"yesterdayMinor":100}"#.utf8))
        XCTAssertNil(old.thisWeekMinor, "A snapshot written before the week was included")
        XCTAssertEqual(old.yesterdayMinor, 100)
    }
}
