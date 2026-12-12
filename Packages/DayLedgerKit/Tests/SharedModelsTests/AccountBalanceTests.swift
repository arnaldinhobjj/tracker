import XCTest
@testable import SharedModels

final class AccountBalanceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func day(_ offset: Int, hour: Int = 12) -> Date {
        let base = calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: hour))!
        return calendar.date(byAdding: .day, value: offset, to: base)!
    }

    private func balance(_ id: String, _ minor: Int, kind: BalanceAccountKind = .account, connection: String = "c1",
                         currency: String = "GBP", at date: Date = Date(timeIntervalSince1970: 0)) -> AccountBalance {
        AccountBalance(accountID: id, connectionID: connection, name: id, providerName: "Bank", kind: kind,
                       currency: currency, currentMinor: minor, updatedAt: date)
    }

    func testSignedMinorUnits() {
        XCTAssertEqual(AccountBalance.minorUnits(fromMajor: 1150.25), 115_025)
        XCTAssertEqual(AccountBalance.minorUnits(fromMajor: -20.1), -2_010)
        XCTAssertEqual(AccountBalance.minorUnits(fromMajor: 0), 0)
    }

    func testCardsCountAgainstTheTotal() {
        var history = BalanceHistory()
        history.record([balance("current", 100_000), balance("savings", 50_000), balance("card", 20_000, kind: .card)],
                       refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(0), calendar: calendar)
        let summary = history.summary(connectedIDs: ["c1"], now: day(0), calendar: calendar)
        XCTAssertEqual(summary.totalMinor, 130_000)
        XCTAssertEqual(summary.balances.map(\.accountID), ["current", "savings", "card"])
        XCTAssertEqual(summary.trend.count, 1)
        XCTAssertNil(summary.changeMinor, "One day is not a trend")
    }

    func testTheTrendCarriesBalancesForwardAndKeepsTheDaysLastFetch() {
        var history = BalanceHistory()
        // Two banks fetched on day 0; on day 1 only the first one answers (twice).
        history.record([balance("a", 10_000), balance("b", 5_000, connection: "c2")],
                       refreshedConnectionIDs: ["c1", "c2"], connectedIDs: ["c1", "c2"], now: day(0), calendar: calendar)
        history.record([balance("a", 9_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1", "c2"],
                       now: day(1, hour: 9), calendar: calendar)
        history.record([balance("a", 8_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1", "c2"],
                       now: day(1, hour: 18), calendar: calendar)
        let summary = history.summary(connectedIDs: ["c1", "c2"], now: day(1), calendar: calendar)
        XCTAssertEqual(summary.trend.map(\.totalMinor), [15_000, 13_000])
        XCTAssertEqual(summary.trend.map(\.day), [calendar.startOfDay(for: day(0)), calendar.startOfDay(for: day(1))])
        XCTAssertEqual(summary.changeMinor, -2_000)
        XCTAssertEqual(summary.totalMinor, 13_000)
    }

    func testADisconnectedBankLeavesTheTotalAndTheTrend() {
        var history = BalanceHistory()
        history.record([balance("a", 10_000), balance("b", 5_000, connection: "c2")],
                       refreshedConnectionIDs: ["c1", "c2"], connectedIDs: ["c1", "c2"], now: day(0), calendar: calendar)
        history.record([balance("b", 6_000, connection: "c2")], refreshedConnectionIDs: ["c2"], connectedIDs: ["c1", "c2"],
                       now: day(1), calendar: calendar)
        // Shown without c2 before the next fetch...
        let shown = history.summary(connectedIDs: ["c1"], now: day(1), calendar: calendar)
        XCTAssertEqual(shown.totalMinor, 10_000)
        XCTAssertEqual(shown.trend.map(\.totalMinor), [10_000, 10_000])
        // ...and gone from storage after it.
        history.record([balance("a", 11_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(2), calendar: calendar)
        XCTAssertEqual(Set(history.latest.keys), ["a"])
        XCTAssertTrue(history.days.allSatisfy { $0.netMinor["b"] == nil })
    }

    func testAnAccountTheBankNoLongerReturnsIsDropped() {
        var history = BalanceHistory()
        history.record([balance("a", 10_000), balance("closed", 1_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"],
                       now: day(0), calendar: calendar)
        history.record([balance("a", 10_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(1), calendar: calendar)
        XCTAssertEqual(history.summary(connectedIDs: ["c1"], now: day(1), calendar: calendar).totalMinor, 10_000)
    }

    func testAFailedBankKeepsItsLastBalance() {
        var history = BalanceHistory()
        history.record([balance("a", 10_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(0), calendar: calendar)
        history.record([], refreshedConnectionIDs: [], connectedIDs: ["c1"], now: day(1), calendar: calendar)
        XCTAssertEqual(history.summary(connectedIDs: ["c1"], now: day(1), calendar: calendar).totalMinor, 10_000)
    }

    func testTheTrendCoversNinetyDaysAndHistoryIsTrimmed() {
        var history = BalanceHistory()
        for offset in 0..<200 {
            history.record([balance("a", offset * 100)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"],
                           now: day(offset), calendar: calendar)
        }
        XCTAssertEqual(history.days.count, BalanceHistory.keptDays + 1)
        let summary = history.summary(connectedIDs: ["c1"], now: day(199), calendar: calendar)
        XCTAssertEqual(summary.trend.count, BalanceHistory.trendDays)
        XCTAssertEqual(summary.trend.first?.totalMinor, 110 * 100)
        XCTAssertEqual(summary.changeMinor, 89 * 100)
    }

    func testABankSilentForLongerThanTheHistoryStillCountsInTheTrend() {
        var history = BalanceHistory()
        history.record([balance("a", 10_000), balance("b", 5_000, connection: "c2")],
                       refreshedConnectionIDs: ["c1", "c2"], connectedIDs: ["c1", "c2"], now: day(0), calendar: calendar)
        // Only c1 answers for the next 200 days.
        for offset in 1...200 {
            history.record([balance("a", 10_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1", "c2"],
                           now: day(offset), calendar: calendar)
        }
        let summary = history.summary(connectedIDs: ["c1", "c2"], now: day(200), calendar: calendar)
        XCTAssertEqual(summary.totalMinor, 15_000)
        XCTAssertEqual(Set(summary.trend.map(\.totalMinor)), [15_000])
        XCTAssertLessThanOrEqual(history.days.count, BalanceHistory.keptDays + 1)
    }

    func testOtherCurrenciesStayOutOfTheTotal() {
        var history = BalanceHistory()
        history.record([balance("gbp", 10_000), balance("eur", 5_000, currency: "EUR")],
                       refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(0), calendar: calendar)
        let summary = history.summary(connectedIDs: ["c1"], now: day(0), calendar: calendar)
        XCTAssertEqual(summary.currency, "GBP")
        XCTAssertEqual(summary.totalMinor, 10_000)
        XCTAssertEqual(summary.otherCurrencyCount, 1)
        XCTAssertEqual(summary.trend.map(\.totalMinor), [10_000])
        XCTAssertEqual(summary.balances.count, 2)
    }

    func testNothingConnectedShowsNothing() {
        var history = BalanceHistory()
        history.record([balance("a", 10_000)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"], now: day(0), calendar: calendar)
        XCTAssertTrue(history.summary(connectedIDs: [], now: day(0), calendar: calendar).isEmpty)
        history.removeAll()
        XCTAssertTrue(history.summary(connectedIDs: ["c1"], now: day(0), calendar: calendar).isEmpty)
    }

    func testHistoryRoundTripsThroughJSON() throws {
        var history = BalanceHistory()
        history.record([balance("a", 10_000, kind: .card)], refreshedConnectionIDs: ["c1"], connectedIDs: ["c1"],
                       now: day(0), calendar: calendar)
        let decoded = try JSONDecoder().decode(BalanceHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(decoded, history)
    }
}
