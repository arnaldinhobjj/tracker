@testable import SharedModels
import XCTest

final class SpendingHighlightsTests: XCTestCase {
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
                    excluded: Bool = false, id: String = UUID().uuidString) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func income(_ pence: Int, _ at: Date) -> BankTransaction {
        tx("Employer", pence, at, .income, direction: .credit, bankCategory: "CREDIT")
    }

    func testSpentSincePayday() throws {
        let now = date(3, 10, 15)
        let transactions = [
            income(250_000, date(2, 28, 9)),
            income(180_000, date(3, 1, 9)),
            income(500, date(3, 5, 9)),                          // Interest: too small.
            tx("Before", 9_999, date(3, 1, 8)),
            tx("Tesco", 4_000, date(3, 2)),
            tx("Tesco", 1_000, date(3, 3), direction: .credit),   // A refund.
            tx("Pret", 600, date(3, 10, 9)),
        ]
        let payday = try XCTUnwrap(SpendingInsights.sincePayday(transactions, now: now, calendar: calendar))
        XCTAssertEqual(payday.payday, date(3, 1, 9))
        XCTAssertEqual(payday.incomeMinor, 180_000)
        XCTAssertEqual(payday.spentMinor, 3_600)
        XCTAssertEqual(payday.days, 10, "1 to 10 March")

        XCTAssertNil(SpendingInsights.sincePayday([income(180_000, date(1, 1))], now: now, calendar: calendar), "Too long ago")
        XCTAssertNil(SpendingInsights.sincePayday([tx("Tesco", 4_000, date(3, 2))], now: now, calendar: calendar))
        XCTAssertEqual(SpendingInsights.sincePayday([income(180_000, date(3, 10, 9))], now: now, calendar: calendar)?.days, 1)
    }

    func testSmallPurchases() {
        let small = SpendingInsights.smallPurchases([
            tx("Pret", 350, date(3, 1)), tx("Bus", 499, date(3, 2)), tx("Lunch", 500, date(3, 3)),
            tx("Refund", 200, date(3, 4), direction: .credit), tx("Shared", 300, date(3, 5), excluded: true),
        ])
        XCTAssertEqual(small, SmallPurchases(count: 2, totalMinor: 849), "Under £5 only; £5 itself isn't small")
    }

    func testNewMerchants() {
        let earlier = [tx("TESCO", 2_000, date(1, 5)), tx("Refunder", 900, date(1, 6), direction: .credit)]
        let current = [tx("Tesco", 3_000, date(3, 1)), tx("Gym", 4_000, date(3, 2)), tx("Refunder", 1_500, date(3, 3)),
                       tx("Gym", 1_000, date(3, 4))]
        let new = SpendingInsights.newMerchants(current, earlier: earlier, hasEarlierHistory: true)
        XCTAssertEqual(new.map(\.merchant), ["Gym", "Refunder"], "Only a refund before isn't a payment")
        XCTAssertEqual(new.first?.amountMinor, 5_000)
        XCTAssertTrue(SpendingInsights.newMerchants(current, earlier: [], hasEarlierHistory: false).isEmpty)
    }

    func testMostExpensiveDay() {
        let days = [DailySpend(day: date(3, 1, 0), amountMinor: 1_000), DailySpend(day: date(3, 2, 0), amountMinor: 5_000),
                    DailySpend(day: date(3, 3, 0), amountMinor: 5_000), DailySpend(day: date(3, 4, 0), amountMinor: -200)]
        XCTAssertEqual(SpendingInsights.mostExpensiveDay(days)?.day, date(3, 2, 0), "The earlier of two equal days")
        XCTAssertNil(SpendingInsights.mostExpensiveDay([DailySpend(day: date(3, 1, 0), amountMinor: 0)]))
    }

    func testMerchantRises() {
        let previous = [tx("Deliveroo", 2_000, date(2, 1)), tx("Tesco", 10_000, date(2, 2)), tx("Pret", 500, date(2, 3)),
                        tx("Boots", 1_000, date(2, 4))]
        let current = [tx("DELIVEROO", 6_500, date(3, 1)), tx("Tesco", 9_000, date(3, 2)), tx("Pret", 550, date(3, 3)),
                       tx("Boots", 2_200, date(3, 4)), tx("New place", 9_999, date(3, 5))]
        let rises = SpendingInsights.merchantRises(current: current, previous: previous)
        XCTAssertEqual(rises.map(\.merchant), ["DELIVEROO", "Boots"], "Pret rose by under £1; New place wasn't paid before")
        XCTAssertEqual(rises.first?.changeMinor, 4_500)
        XCTAssertEqual(SpendingInsights.merchantRises(current: current, previous: previous, limit: 1).count, 1)
    }

    func testMerchantHistory() {
        let this = tx("Pret", 400, date(3, 10), id: "this")
        let others = [tx("Pret", 400, date(3, 1)), tx("Pret", 400, date(3, 5)), tx("Pret", 400, date(3, 12)),
                      tx("Pret", 400, date(3, 6), direction: .credit)]
        let history = SpendingInsights.merchantHistory(of: this, others: others + [this])
        XCTAssertEqual(history.paymentCount, 4, "Refunds aren't payments; this one isn't counted twice")
        XCTAssertEqual(history.previousPayment, date(3, 5))
        XCTAssertNil(SpendingInsights.merchantHistory(of: this, others: []).previousPayment)
    }

    func testMerchantSummaryCSV() {
        let csv = CSVExport.merchantSummary([
            tx("Tesco", 1_250, date(3, 1)), tx("TESCO", 750, date(3, 2)), tx("=SUM(A1)", 300, date(3, 3)),
            tx("Salary", 100_000, date(3, 4), .income, direction: .credit, bankCategory: "CREDIT"),
        ])
        XCTAssertEqual(csv, ["Merchant,Payments,Spent", "TESCO,2,20.00", "'=SUM(A1),1,3.00"].joined(separator: "\r\n") + "\r\n")
    }

    func testMonthTotalFromAnEarlierVersionStillDecodes() throws {
        let json = #"{"month":0,"spentMinor":1234}"#.data(using: .utf8)!
        let total = try JSONDecoder().decode(WidgetSnapshot.MonthTotal.self, from: json)
        XCTAssertEqual(total.spentMinor, 1_234)
        XCTAssertNil(total.topCategory)
        XCTAssertNil(total.topCategoryMinor)
    }
}
