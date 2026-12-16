@testable import SharedModels
import XCTest

final class CashFlowTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "M", rawDescription: "M", amountMinor: pence,
                        direction: direction, bankCategory: category == .income ? "CREDIT" : category == .transfer ? "TRANSFER" : "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func pay(_ pence: Int, _ at: Date) -> BankTransaction {
        tx(pence, at, .income, direction: .credit)
    }

    func testTwelveMonthsOldestFirstWithTheCurrentOneUnderWay() {
        let now = date(2026, 12, 16)
        let flow = CashFlowCalculator.cashFlow(transactions: [], earliest: date(2020, 1, 1), now: now, calendar: calendar)
        XCTAssertEqual(flow.months.count, 12)
        XCTAssertEqual(flow.months.first?.month, date(2026, 1, 1, 0))
        XCTAssertEqual(flow.months.last?.month, date(2026, 12, 1, 0))
        XCTAssertEqual(flow.months.filter(\.isUnderWay).map(\.month), [date(2026, 12, 1, 0)])
        XCTAssertFalse(flow.hasActivity)
    }

    func testInOutAndLeftLeaveOutTransfersAndExcludedPayments() {
        let now = date(2026, 3, 10)
        let transactions = [
            pay(200_000, date(2026, 2, 25)),
            tx(50_000, date(2026, 2, 26)),
            tx(5_000, date(2026, 2, 27), direction: .credit),                       // A refund: less out, not income.
            tx(90_000, date(2026, 2, 27), .transfer),                               // To savings.
            tx(90_000, date(2026, 2, 28), .transfer, direction: .credit),           // From another account.
            tx(30_000, date(2026, 2, 28), excluded: true),
            pay(10_000, date(2026, 3, 1)),
            tx(25_000, date(2026, 3, 2)),
        ]
        let flow = CashFlowCalculator.cashFlow(transactions: transactions, earliest: date(2026, 2, 1), now: now, calendar: calendar)
        XCTAssertEqual(flow.months.map(\.month), [date(2026, 2, 1, 0), date(2026, 3, 1, 0)], "Nothing before the first transaction")
        let february = flow.months[0]
        XCTAssertEqual(february.inMinor, 200_000)
        XCTAssertEqual(february.outMinor, 45_000)
        XCTAssertEqual(february.leftMinor, 155_000)
        XCTAssertFalse(february.isUnderWay)
        XCTAssertEqual(flow.months[1].leftMinor, -15_000)
        XCTAssertTrue(flow.months[1].isUnderWay)
        XCTAssertEqual(flow.totalLeftMinor, 140_000)
    }

    func testAveragesUseFinishedMonthsOnly() {
        let now = date(2026, 4, 5)
        let transactions = [
            pay(100_000, date(2026, 1, 28)), tx(80_000, date(2026, 1, 10)),
            pay(100_000, date(2026, 2, 28)), tx(130_000, date(2026, 2, 10)),
            pay(100_000, date(2026, 3, 28)), tx(60_000, date(2026, 3, 10)),
            tx(99_000, date(2026, 4, 2)),                                           // The month under way.
        ]
        let flow = CashFlowCalculator.cashFlow(transactions: transactions, earliest: date(2026, 1, 3), now: now, calendar: calendar)
        XCTAssertEqual(flow.finishedMonths.count, 3)
        XCTAssertEqual(flow.averageInMinor, 100_000)
        XCTAssertEqual(flow.averageOutMinor, 90_000)
        XCTAssertEqual(flow.averageLeftMinor, 10_000)
        XCTAssertEqual(flow.monthsShort, 1)
        XCTAssertEqual(flow.lastFinishedMonth?.month, date(2026, 3, 1, 0))
        XCTAssertEqual(flow.currentMonth?.outMinor, 99_000)
    }

    func testNoFinishedMonthMeansNoAverage() {
        let now = date(2026, 4, 5)
        let flow = CashFlowCalculator.cashFlow(transactions: [tx(1_000, date(2026, 4, 1))], earliest: date(2026, 4, 1),
                                               now: now, calendar: calendar)
        XCTAssertEqual(flow.months.count, 1)
        XCTAssertNil(flow.averageInMinor)
        XCTAssertNil(flow.averageLeftMinor)
        XCTAssertTrue(flow.hasActivity)
    }

    func testWithoutAnEarliestDateOnlyMonthsWithTransactionsShow() {
        let now = date(2026, 4, 5)
        let flow = CashFlowCalculator.cashFlow(transactions: [tx(1_000, date(2026, 2, 1))], earliest: nil, now: now, calendar: calendar)
        XCTAssertEqual(flow.months.map(\.month), [date(2026, 2, 1, 0)])
    }

    func testTransactionsOutsideTheWindowAreIgnored() {
        let now = date(2026, 12, 16)
        let flow = CashFlowCalculator.cashFlow(transactions: [pay(5_000, date(2025, 12, 31)), pay(7_000, date(2027, 1, 1))],
                                               earliest: date(2020, 1, 1), now: now, calendar: calendar)
        XCTAssertFalse(flow.hasActivity)
    }

    func testWindowStart() {
        XCTAssertEqual(CashFlowCalculator.windowStart(now: date(2026, 12, 16), calendar: calendar), date(2026, 1, 1, 0))
        XCTAssertEqual(CashFlowCalculator.windowStart(now: date(2026, 3, 1), count: 3, calendar: calendar), date(2026, 1, 1, 0))
    }
}
