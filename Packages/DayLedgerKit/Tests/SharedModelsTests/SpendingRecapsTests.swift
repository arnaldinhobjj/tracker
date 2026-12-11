@testable import SharedModels
import XCTest

final class SpendingRecapsTests: XCTestCase {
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

    func testLastPurchase() {
        let morning = tx("Pret", 400, date(4, 2, 9))
        let evening = tx("Tesco", 2_000, date(4, 2, 19))
        let undated = tx("Boots", 500, date(4, 2, 23), hasTime: false)
        XCTAssertEqual(SpendingInsights.lastPurchase([morning, evening, undated])?.merchant, "Tesco", "A date alone says nothing about when")
        XCTAssertNil(SpendingInsights.lastPurchase([morning, undated]), "One timed purchase would repeat the first")
        XCTAssertNil(SpendingInsights.lastPurchase([morning, tx("Refund", 300, date(4, 2, 20), direction: .credit)]))
    }

    func testAveragePerSpendingDay() {
        let daily = [DailySpend(day: date(4, 1, 0), amountMinor: 1_000), DailySpend(day: date(4, 2, 0), amountMinor: 0),
                     DailySpend(day: date(4, 3, 0), amountMinor: 2_001)]
        XCTAssertEqual(SpendingInsights.averagePerSpendingDayMinor(daily), 1_501, "£30.01 over the two days with spending")
        XCTAssertNil(SpendingInsights.averagePerSpendingDayMinor(Array(daily.prefix(2))))
    }

    func testBusiestDay() {
        let saturday = [tx("a", 100, date(4, 6, 9)), tx("b", 200, date(4, 6, 12)), tx("c", 300, date(4, 6, 18))]
        let monday = [tx("d", 100, date(4, 8, 9)), tx("e", 100, date(4, 8, 10))]
        let busiest = SpendingInsights.busiestDay(saturday + monday, calendar: calendar)
        XCTAssertEqual(busiest, DayPurchases(day: calendar.startOfDay(for: date(4, 6)), count: 3))
        XCTAssertNil(SpendingInsights.busiestDay(saturday, calendar: calendar), "Purchases on one day only")
        XCTAssertNil(SpendingInsights.busiestDay(Array(saturday.prefix(2)) + monday, calendar: calendar), "Two at most")
        let tuesday = [tx("f", 100, date(4, 9, 9)), tx("g", 100, date(4, 9, 10)), tx("h", 100, date(4, 9, 11))]
        XCTAssertEqual(SpendingInsights.busiestDay(tuesday + saturday, calendar: calendar)?.day, calendar.startOfDay(for: date(4, 6)),
                       "The earliest on a tie")
    }

    func testLowestMonth() {
        let months = [MonthlySpend(month: date(1, 1, 0), amountMinor: 30_000), MonthlySpend(month: date(2, 1, 0), amountMinor: 20_000),
                      MonthlySpend(month: date(3, 1, 0), amountMinor: 0), MonthlySpend(month: date(4, 1, 0), amountMinor: 5_000)]
        XCTAssertEqual(SpendingInsights.lowestMonth(months, excluding: date(4, 1, 0))?.month, date(2, 1, 0),
                       "The month under way and months without spending left out")
        XCTAssertEqual(SpendingInsights.lowestMonth(months)?.month, date(4, 1, 0))
        XCTAssertNil(SpendingInsights.lowestMonth(Array(months.prefix(1))))
        XCTAssertNil(SpendingInsights.lowestMonth([MonthlySpend(month: date(1, 1, 0), amountMinor: 1_000),
                                                   MonthlySpend(month: date(2, 1, 0), amountMinor: 1_000)]))
    }

    func testLongestRunning() {
        func payment(_ merchant: String, firstPaid: Date?) -> RecurringPayment {
            RecurringPayment(merchant: merchant, category: .subscriptions, cadence: .monthly, amountMinor: 999, occurrences: 3,
                             lastPaid: date(4, 1), nextExpected: date(5, 1), firstPaid: firstPaid)
        }
        let payments = [payment("Spotify", firstPaid: date(2, 1)), payment("Netflix", firstPaid: date(1, 1)),
                        payment("Gym", firstPaid: nil)]
        XCTAssertEqual(RecurringPaymentDetector.longestRunning(payments)?.merchant, "Netflix")
        XCTAssertNil(RecurringPaymentDetector.longestRunning(Array(payments.suffix(2))), "Only one with a first payment")
    }

    func testTransfersCSV() {
        let transactions = [tx("To savings", 50_000, date(4, 10), .transfer), tx("Tesco", 2_000, date(4, 2)),
                            tx("From savings", 10_000, date(4, 3), .transfer, direction: .credit)]
        XCTAssertEqual(CSVExport.transfers(transactions, timeZone: calendar.timeZone), """
        Date,Description,Direction,Amount,Currency\r
        2024-04-03,From savings,In,100.00,GBP\r
        2024-04-10,To savings,Out,500.00,GBP\r

        """)
    }
}
