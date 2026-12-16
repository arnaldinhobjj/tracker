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

    func testTheConsentEndDateFromTrueLayerReplacesTheEstimate() {
        var connected = connection(connectedAt: date(2026, 3, 1, 15))
        connected.consentExpiresAt = date(2026, 5, 10, 9)
        XCTAssertEqual(connected.accessExpiresAt(calendar: calendar), date(2026, 5, 10, 9))
        XCTAssertEqual(connected.estimatedAccessExpiresAt(calendar: calendar), date(2026, 5, 30, 15))
        XCTAssertEqual(connected.daysUntilAccessExpires(now: date(2026, 5, 8), calendar: calendar), 2)
    }

    func testMeReadsConsentExpiresAtWithOrWithoutFractions() throws {
        let json = #"{"results":[{"provider":{"display_name":"Monzo","provider_id":"ob-monzo"},"consent_expires_at":"2026-05-10T08:00:00Z"}]}"#
        let me = try JSONDecoder.trueLayer.decode(TLResults<TLMe>.self, from: Data(json.utf8)).results.first
        XCTAssertEqual(me?.consentExpiryDate, Date(timeIntervalSince1970: 1_778_400_000))
        let fractional = #"{"results":[{"consent_expires_at":"2026-05-10T08:00:00.123Z"}]}"#
        let withFractions = try JSONDecoder.trueLayer.decode(TLResults<TLMe>.self, from: Data(fractional.utf8)).results.first
        XCTAssertEqual(withFractions?.consentExpiryDate?.timeIntervalSince1970 ?? 0, 1_778_400_000.123, accuracy: 0.001)
        let missing = try JSONDecoder.trueLayer.decode(TLResults<TLMe>.self, from: Data(#"{"results":[{}]}"#.utf8)).results.first
        XCTAssertNil(missing?.consentExpiryDate)
    }

    func testConnectionsSavedBeforeTheEndDateWasReadStillLoad() throws {
        let old = #"{"id":"c1","providerName":"Monzo","connectedAt":0,"needsReconnect":false}"#
        let decoded = try JSONDecoder().decode(BankConnection.self, from: Data(old.utf8))
        XCTAssertNil(decoded.consentExpiresAt)
    }

    func testTheStoreKeepsTheEndDate() {
        let defaults = UserDefaults(suiteName: "BankConnectionExpiryTests.\(UUID().uuidString)")!
        let store = BankConnectionStore(defaults: defaults)
        store.upsert(connection(connectedAt: date(2026, 3, 1)))
        store.setConsentExpiresAt(date(2026, 5, 10), id: "c1")
        XCTAssertEqual(store.all().first?.consentExpiresAt, date(2026, 5, 10))
    }
}
