import Foundation
@testable import SharedModels
import XCTest

final class NoSpendChallengeTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    /// 2026-12-16, a Wednesday, at noon.
    private let wednesday = Date(timeIntervalSince1970: 1_797_422_400)

    private func day(_ offset: Int, hour: Int = 12) -> Date {
        let start = calendar.startOfDay(for: wednesday)
        return calendar.date(byAdding: .hour, value: offset * 24 + hour, to: start)!
    }

    private func payment(_ id: String, at date: Date, direction: TransactionDirection = .debit,
                         category: SpendCategory = .eatingOut) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc", merchant: "Costa", rawDescription: "COSTA", amountMinor: 350,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: date, hasTime: true, isPending: false)
    }

    func testThisWeekendIsTheComingSaturdayAndSunday() {
        let days = NoSpendChallenge.thisWeekend(now: wednesday, calendar: calendar)
        XCTAssertEqual(days, [day(3, hour: 0), day(4, hour: 0)])
        XCTAssertEqual(NoSpendChallenge.thisWeekend(now: day(4), calendar: calendar), [day(4, hour: 0)])
        XCTAssertEqual(NoSpendChallenge.nextSevenDays(now: wednesday, calendar: calendar).count, 7)
    }

    func testProgressCountsDaysDoneAndLeft() {
        let challenge = NoSpendChallenge(days: NoSpendChallenge.nextSevenDays(now: wednesday, calendar: calendar), calendar: calendar)
        XCTAssertEqual(challenge.state(payments: [], now: wednesday, calendar: calendar), .running(done: 0, left: 7))
        XCTAssertEqual(challenge.state(payments: [], now: day(2), calendar: calendar), .running(done: 2, left: 5))
        XCTAssertEqual(challenge.state(payments: [], now: day(7), calendar: calendar), .completed(days: 7))

        let weekend = NoSpendChallenge(days: NoSpendChallenge.thisWeekend(now: wednesday, calendar: calendar), calendar: calendar)
        XCTAssertEqual(weekend.state(payments: [], now: wednesday, calendar: calendar), .upcoming(startsOn: day(3, hour: 0)))
    }

    func testOnlySpendingOnTheChallengeDaysBreaksIt() {
        var challenge = NoSpendChallenge(days: [day(0), day(1)], calendar: calendar)
        let payments = [
            payment("before", at: day(-1)),
            payment("refund", at: day(0), direction: .credit),
            payment("transfer", at: day(0), category: .transfer),
        ]
        XCTAssertEqual(challenge.state(payments: payments, now: day(1), calendar: calendar), .running(done: 1, left: 1))

        let coffee = payment("coffee", at: day(1, hour: 9))
        XCTAssertEqual(challenge.state(payments: payments + [coffee], now: day(1), calendar: calendar), .broken(paymentIDs: ["coffee"]))

        // "That one doesn't count".
        challenge.ignore(paymentID: "coffee")
        XCTAssertEqual(challenge.state(payments: payments + [coffee], now: day(1), calendar: calendar), .running(done: 1, left: 1))
    }

    func testDaysAreTidiedAndStored() throws {
        let challenge = NoSpendChallenge(days: [day(2), day(0), day(2, hour: 18)], calendar: calendar)
        XCTAssertEqual(challenge.days, [day(0, hour: 0), day(2, hour: 0)])
        XCTAssertEqual(challenge.interval(calendar: calendar), DateInterval(start: day(0, hour: 0), end: day(3, hour: 0)))

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NoSpendChallengeTests.\(UUID().uuidString)"))
        challenge.save(to: defaults)
        XCTAssertEqual(NoSpendChallenge.load(from: defaults), challenge)
        NoSpendChallenge.clear(from: defaults)
        XCTAssertNil(NoSpendChallenge.load(from: defaults))
    }
}
