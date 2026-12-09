@testable import SharedModels
import XCTest

final class SpendingHabitsTests: XCTestCase {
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

    func testByTimeOfDay() {
        let transactions = [tx("Pret", 400, date(3, 1, 8)), tx("Lunch", 900, date(3, 1, 13)), tx("Taxi", 1_500, date(3, 1, 23)),
                            tx("Kebab", 100, date(3, 2, 2)), tx("No time", 5_000, date(3, 2, 12), hasTime: false),
                            tx("Refund", 300, date(3, 2, 9), direction: .credit)]
        XCTAssertEqual(SpendingInsights.byTimeOfDay(transactions, calendar: calendar), [
            TimeOfDaySpend(part: .morning, amountMinor: 400, paymentCount: 1),
            TimeOfDaySpend(part: .afternoon, amountMinor: 900, paymentCount: 1),
            TimeOfDaySpend(part: .evening, amountMinor: 0, paymentCount: 0),
            TimeOfDaySpend(part: .night, amountMinor: 1_600, paymentCount: 2),
        ], "11pm and 2am are both night; a payment without a time and a refund don't count")
        XCTAssertTrue(SpendingInsights.byTimeOfDay([tx("No time", 5_000, date(3, 2), hasTime: false)], calendar: calendar).isEmpty)
    }

    func testUsualWeekday() {
        // Saturdays 2, 9 and 16 March 2024, and Tuesday the 5th.
        let saturdays = [tx("Market", 2_000, date(3, 2)), tx("Market", 2_000, date(3, 9)), tx("Market", 2_000, date(3, 16))]
        XCTAssertEqual(SpendingInsights.usualWeekday(saturdays + [tx("Market", 2_000, date(3, 5))], calendar: calendar), 7)
        XCTAssertNil(SpendingInsights.usualWeekday(Array(saturdays.prefix(2)), calendar: calendar), "Too few payments")
        XCTAssertNil(SpendingInsights.usualWeekday(Array(saturdays.prefix(2)) + [tx("Market", 2_000, date(3, 5)),
                                                                                  tx("Market", 2_000, date(3, 12))], calendar: calendar),
                     "Two weekdays tie")
    }

    func testProjectedAgainstAverage() {
        XCTAssertEqual(SpendingInsights.projectedAgainstAverageMinor(projectedMinor: 12_000, averageMinor: 10_000), 2_000)
        XCTAssertEqual(SpendingInsights.projectedAgainstAverageMinor(projectedMinor: 8_000, averageMinor: 10_000), -2_000)
        XCTAssertNil(SpendingInsights.projectedAgainstAverageMinor(projectedMinor: 10_050, averageMinor: 10_000), "Under £1")
        XCTAssertNil(SpendingInsights.projectedAgainstAverageMinor(projectedMinor: nil, averageMinor: 10_000))
        XCTAssertNil(SpendingInsights.projectedAgainstAverageMinor(projectedMinor: 10_000, averageMinor: 0))
    }

    func testOverBudgetAgain() {
        let statuses = [BudgetStatus(category: .eatingOut, limitMinor: 5_000, spentMinor: 6_000),
                        BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 25_000),
                        BudgetStatus(category: .coffee, limitMinor: 1_000, spentMinor: 500)]
        let lastMonth = [CategorySpend(category: .eatingOut, amountMinor: 7_000), CategorySpend(category: .groceries, amountMinor: 15_000),
                         CategorySpend(category: .coffee, amountMinor: 3_000)]
        XCTAssertEqual(BudgetCalculator.overAgain(statuses, lastMonth: lastMonth), [.eatingOut],
                       "Groceries was under last month; coffee isn't over now")
    }

    func testRegularPaymentsPerDay() {
        let payments = [
            RecurringPayment(merchant: "Spotify", category: .subscriptions, cadence: .monthly, amountMinor: 1_000, occurrences: 3,
                             lastPaid: date(3, 1), nextExpected: date(4, 1)),
            RecurringPayment(merchant: "Veg box", category: .groceries, cadence: .weekly, amountMinor: 500, occurrences: 3,
                             lastPaid: date(3, 1), nextExpected: date(3, 8)),
        ]
        XCTAssertEqual(RecurringPaymentDetector.dailyCostMinor(payments), 104, "£380 a year over 365 days")
        XCTAssertEqual(RecurringPaymentDetector.dailyCostMinor([]), 0)
    }

    func testCategoriesByMonthCSV() {
        let transactions = [tx("Tesco", 1_000, date(1, 5), .groceries), tx("Pret", 400, date(1, 6), .coffee),
                            tx("Tesco", 2_000, date(2, 5), .groceries),
                            tx("Salary", 200_000, date(3, 1), .income, direction: .credit)]
        XCTAssertEqual(CSVExport.categoriesByMonth(transactions, calendar: calendar), """
        Month,Groceries,Coffee,Total\r
        2024-01,10.00,4.00,14.00\r
        2024-02,20.00,0.00,20.00\r

        """, "March had only income")
    }

    func testNewSnapshotFieldsAreOptional() throws {
        let month = WidgetSnapshot.MonthTotal(month: date(3, 1, 0), spentMinor: 10_000, regularPaymentsMonthlyMinor: 4_500,
                                              regularPaymentsCount: 3)
        XCTAssertEqual(month.regularPayments?.monthlyMinor, 4_500)
        XCTAssertEqual(month.regularPayments?.count, 3)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: JSONEncoder().encode(month)), month)
        let oldMonth = try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: Data(#"{"month":0,"spentMinor":500}"#.utf8))
        XCTAssertNil(oldMonth.regularPayments)

        let days = WidgetSnapshot.RecentDays(day: date(3, 1, 0), yesterdayMinor: nil, typicalDayMinor: nil,
                                             biggestTodayMerchant: "Currys", biggestTodayMinor: 6_000)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.RecentDays.self, from: JSONEncoder().encode(days)), days)
        let oldDays = try JSONDecoder().decode(WidgetSnapshot.RecentDays.self, from: Data(#"{"day":0}"#.utf8))
        XCTAssertNil(oldDays.biggestTodayMerchant)
        XCTAssertNil(oldDays.biggestTodayMinor)
    }
}
