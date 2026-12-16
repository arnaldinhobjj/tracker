import Foundation
@testable import SharedModels
import XCTest

final class RoundUpsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ amount: Int, _ when: Date, direction: TransactionDirection = .debit,
                    category: SpendCategory = .groceries, bankCategory: String = "PURCHASE",
                    excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: amount,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: when,
                        hasTime: true, isPending: false, isExcludedFromSpending: excluded)
    }

    func testOnePaymentRoundsUpToTheNextPound() {
        XCTAssertEqual(RoundUps.roundUpMinor(340), 60)
        XCTAssertEqual(RoundUps.roundUpMinor(1_299), 1)
        XCTAssertEqual(RoundUps.roundUpMinor(500), 0, "A whole pound adds nothing")
        XCTAssertEqual(RoundUps.roundUpMinor(0), 0)
    }

    func testLastMonthCountsOnlyLastMonthsSpending() {
        let now = date(12, 16)
        let transactions = [
            tx("coffee", 340, date(11, 3)),          // 60p
            tx("lunch", 1_275, date(11, 30, 23)),    // 25p, late on the last day
            tx("round", 2_000, date(11, 10)),        // whole pounds: nothing
            tx("refund", 450, date(11, 12), direction: .credit, bankCategory: "CREDIT"),
            tx("move", 1_010, date(11, 14), category: .transfer),
            tx("left out", 990, date(11, 15), excluded: true),
            tx("this month", 199, date(12, 1, 0)),
            tx("october", 101, date(10, 31, 23)),
        ]
        let roundUps = RoundUps.lastMonth(transactions, now: now, calendar: calendar)
        XCTAssertEqual(roundUps.totalMinor, 85)
        XCTAssertEqual(roundUps.paymentCount, 2)
        XCTAssertEqual(roundUps.month, date(11, 1, 0))
    }

    func testJanuaryLooksBackToDecember() {
        let range = RoundUps.lastMonthRange(now: calendar.date(from: DateComponents(year: 2027, month: 1, day: 2))!,
                                            calendar: calendar)
        XCTAssertEqual(RoundUps.monthKey(range.lowerBound, calendar: calendar), "2026-12")
    }

    func testAddedRoundUpsAreRememberedPerGoalAndMonth() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "round-ups.\(UUID().uuidString)"))
        var added = AddedRoundUps(defaults: defaults)
        added.markAdded(goalID: "holiday", month: date(11, 1, 0), calendar: calendar)
        added.save(to: defaults)

        let read = AddedRoundUps(defaults: defaults)
        XCTAssertTrue(read.wasAdded(goalID: "holiday", month: date(11, 1, 0), calendar: calendar))
        XCTAssertFalse(read.wasAdded(goalID: "car", month: date(11, 1, 0), calendar: calendar))
        XCTAssertFalse(read.wasAdded(goalID: "holiday", month: date(12, 1, 0), calendar: calendar), "A new month offers again")
    }
}
