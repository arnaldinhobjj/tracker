import Foundation
@testable import SharedModels
import XCTest

final class MonthCompareTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func tx(_ amount: Int, _ category: SpendCategory, direction: TransactionDirection = .debit,
                    bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: amount,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: date(2026, 11, 5),
                        hasTime: true, isPending: false)
    }

    func testRowsListEveryCategoryBiggestChangeFirst() {
        let first = [tx(10_000, .groceries), tx(3_000, .coffee), tx(2_000, .transport)]
        let second = [tx(12_000, .groceries), tx(500, .coffee), tx(6_000, .entertainment),
                      tx(1_000, .groceries, direction: .credit), tx(50_000, .transfer)]
        let rows = MonthCompare.rows(first: first, second: second)
        XCTAssertEqual(rows.map(\.category), [.entertainment, .coffee, .transport, .groceries])
        XCTAssertEqual(rows.first?.changeMinor, 6_000)
        XCTAssertEqual(rows[1].changeMinor, -2_500)
        XCTAssertEqual(rows.last?.secondMinor, 11_000, "A refund reduces its own category")
        XCTAssertFalse(rows.contains { $0.category == .transfer })
        let totals = MonthCompare.totals(rows)
        XCTAssertEqual(totals.firstMinor, 15_000)
        XCTAssertEqual(totals.secondMinor, 17_500)
    }

    func testMonthsRunFromTheFirstPaymentToNowNewestFirst() {
        let months = MonthCompare.months(earliest: date(2026, 9, 20), now: date(2026, 12, 16), calendar: calendar)
        XCTAssertEqual(months.count, 4)
        XCTAssertEqual(months.first, calendar.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        XCTAssertEqual(months.last, calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
    }

    func testMonthsStopAtTwoYearsAndWithoutPaymentsShowThisMonth() {
        XCTAssertEqual(MonthCompare.months(earliest: date(2020, 1, 1), now: date(2026, 12, 16), calendar: calendar).count,
                       MonthCompare.maxMonths)
        XCTAssertEqual(MonthCompare.months(earliest: nil, now: date(2026, 12, 16), calendar: calendar).count, 1)
    }
}
