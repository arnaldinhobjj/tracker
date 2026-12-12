import XCTest
@testable import BankKit

final class BankConnectionExpiryTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func connection(connectedAt: Date) -> BankConnection {
        BankConnection(id: "c1", providerName: "Monzo", connectedAt: connectedAt)
    }

    func testAccessExpiresNinetyDaysAfterConnecting() {
        // 1 March + 90 days, across the change to summer time: still the same time of day.
        let connected = connection(connectedAt: date(2026, 3, 1, 15))
        XCTAssertEqual(connected.accessExpiresAt(calendar: calendar), date(2026, 5, 30, 15))
    }

    func testDaysLeftCountsCalendarDays() {
        let connected = connection(connectedAt: date(2026, 3, 1, 15))
        XCTAssertEqual(connected.daysUntilAccessExpires(now: date(2026, 3, 1, 15), calendar: calendar), 90)
        // Late on the day before and early on the day itself.
        XCTAssertEqual(connected.daysUntilAccessExpires(now: date(2026, 5, 29, 23), calendar: calendar), 1)
        XCTAssertEqual(connected.daysUntilAccessExpires(now: date(2026, 5, 30, 1), calendar: calendar), 0)
        XCTAssertEqual(connected.daysUntilAccessExpires(now: date(2026, 6, 2), calendar: calendar), -3)
    }

    func testReconnectingStartsANewNinetyDays() {
        let defaults = UserDefaults(suiteName: "BankConnectionExpiryTests.\(UUID().uuidString)")!
        let store = BankConnectionStore(defaults: defaults)
        store.upsert(connection(connectedAt: date(2026, 3, 1)))
        store.upsert(connection(connectedAt: date(2026, 5, 25)))
        XCTAssertEqual(store.all().count, 1)
        XCTAssertEqual(store.all().first?.daysUntilAccessExpires(now: date(2026, 5, 25), calendar: calendar), 90)
    }
}
