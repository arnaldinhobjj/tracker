@testable import SharedModels
import XCTest

final class PaydayWidgetSnapshotTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func day(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func testTakesTheForecastsRangeAndOutlook() {
        let forecast = PaydayForecast(payday: day(7, 25), days: 24, currency: "GBP", startMinor: 35_000, balancesUpdatedAt: nil,
                                      payments: [], spendLowMinor: 20_000, spendLikelyMinor: 30_000, spendHighMinor: 40_000,
                                      historyDays: 90, basis: .dailyAverage)
        let snapshot = PaydayWidgetSnapshot(forecast, generatedAt: day(7, 1))
        XCTAssertEqual(snapshot.lowMinor, -5_000)
        XCTAssertEqual(snapshot.likelyMinor, 5_000)
        XCTAssertEqual(snapshot.highMinor, 15_000)
        XCTAssertEqual(snapshot.outlook, .tight)
    }

    func testDaysLeftStopsOnPayday() {
        let snapshot = PaydayWidgetSnapshot(payday: day(7, 25), currency: "GBP", lowMinor: 0, likelyMinor: 0, highMinor: 0,
                                            outlook: .comfortable, generatedAt: day(7, 1))
        XCTAssertEqual(snapshot.daysLeft(at: day(7, 24, hour: 23), calendar: calendar), 1)
        XCTAssertNil(snapshot.daysLeft(at: day(7, 25, hour: 8), calendar: calendar))
    }

    func testSameContentIgnoresWhenItWasMade() {
        let a = PaydayWidgetSnapshot(payday: day(7, 25), currency: "GBP", lowMinor: 1, likelyMinor: 2, highMinor: 3,
                                     outlook: .comfortable, generatedAt: day(7, 1))
        var b = a
        b.generatedAt = day(7, 2)
        XCTAssertTrue(a.hasSameContent(as: b))
        b.likelyMinor = 4
        XCTAssertFalse(a.hasSameContent(as: b))
    }

    func testStoreRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("payday-\(UUID().uuidString).json")
        let store = PaydayWidgetStore(fileURL: url)
        defer { store.delete() }
        XCTAssertNil(store.load())
        try store.save(.placeholder)
        XCTAssertEqual(store.load(), .placeholder)
        store.delete()
        XCTAssertNil(store.load())
    }
}
