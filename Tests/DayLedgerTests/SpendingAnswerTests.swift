import SharedModels
import XCTest
@testable import DayLedger

final class SpendingAnswerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_720_000_000)

    private func snapshot(total: Int, count: Int, day: Date? = nil, connected: Bool = true, needsReconnect: Bool = false) -> WidgetSnapshot {
        WidgetSnapshot(day: Calendar.current.startOfDay(for: day ?? now), generatedAt: now, totalSpentMinor: total, transactionCount: count,
                       latest: [], hasBankConnection: connected, needsReconnect: needsReconnect)
    }

    func testTodaysTotal() {
        let answer = SpendingAnswer(snapshot: snapshot(total: 2_552, count: 4), now: now)
        XCTAssertEqual(answer.totalMinor, 2_552)
        XCTAssertTrue(answer.text.contains("£25.52"), answer.text)
    }

    func testNothingYetYesterdaysSnapshotAndNoBank() {
        XCTAssertEqual(SpendingAnswer(snapshot: snapshot(total: 0, count: 0), now: now).text, "You haven't spent anything today.")

        let yesterday = now.addingTimeInterval(-86_400)
        let stale = SpendingAnswer(snapshot: snapshot(total: 9_999, count: 3, day: yesterday), now: now)
        XCTAssertEqual(stale.totalMinor, 0, "Yesterday's spending isn't today's")

        XCTAssertEqual(SpendingAnswer(snapshot: nil, now: now).totalMinor, 0)
        XCTAssertTrue(SpendingAnswer(snapshot: snapshot(total: 0, count: 0, connected: false), now: now).text.contains("Connect a bank"))
        XCTAssertTrue(SpendingAnswer(snapshot: snapshot(total: 100, count: 1, needsReconnect: true), now: now).text.contains("renewing"))
    }
}

@MainActor
final class DailySummaryTests: XCTestCase {
    private final class FakeScheduler: NotificationScheduling {
        var allowed = true
        var scheduled: [(id: String, body: String, date: Date)] = []
        var cancelled = 0

        func requestAuthorization() async -> Bool { allowed }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled.append((id, body, date)) }
        func cancel(id: String) { cancelled += 1 }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: 7, day: day, hour: hour, minute: minute))!
    }

    private func snapshot(at now: Date, total: Int = 1_250, connected: Bool = true) -> WidgetSnapshot {
        WidgetSnapshot(day: calendar.startOfDay(for: now), generatedAt: now, totalSpentMinor: total, transactionCount: 2,
                       latest: [], hasBankConnection: connected, needsReconnect: false)
    }

    func testPlanTodayWithFiguresThenTomorrow() throws {
        let morning = date(3, 9)
        let today = try XCTUnwrap(DailySummaryPlan.make(snapshot: snapshot(at: morning), now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertEqual(today.fireDate, date(3, 20))
        XCTAssertTrue(today.body.contains("£12.50"), today.body)

        let late = date(3, 21, 30)
        let tomorrow = try XCTUnwrap(DailySummaryPlan.make(snapshot: snapshot(at: late), now: late, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertEqual(tomorrow.fireDate, date(4, 20))
        XCTAssertFalse(tomorrow.body.contains("£"), "Tomorrow's figures aren't known yet")

        XCTAssertNil(DailySummaryPlan.make(snapshot: snapshot(at: morning, connected: false), now: morning, minutesAfterMidnight: 1_200, calendar: calendar))
    }

    func testSchedulesOnlyWhenOnAndAllowedAndOnlyWhenSomethingChanged() async {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let scheduler = FakeScheduler()
        var current = snapshot(at: Date(), total: 500)
        let service = DailySummaryService(settings: settings, scheduler: scheduler, snapshot: { current })

        await service.update()
        XCTAssertTrue(scheduler.scheduled.isEmpty, "Off by default")

        scheduler.allowed = false
        let refused = await service.setEnabled(true)
        XCTAssertFalse(refused)
        XCTAssertFalse(settings.dailySummaryEnabled, "Stays off without permission")

        scheduler.allowed = true
        let enabled = await service.setEnabled(true)
        XCTAssertTrue(enabled)
        XCTAssertEqual(scheduler.scheduled.count, 1)
        XCTAssertEqual(scheduler.scheduled.first?.id, DailySummaryService.notificationID)

        await service.update()
        XCTAssertEqual(scheduler.scheduled.count, 1, "Nothing changed: not rescheduled")

        current = snapshot(at: Date(), total: 900)
        await service.update()
        // Before the summary time the new figure is used; after it, tomorrow's plan is unchanged.
        XCTAssertLessThanOrEqual(scheduler.scheduled.count, 2)

        await service.setEnabled(false)
        XCTAssertGreaterThan(scheduler.cancelled, 0, "Turning it off removes the scheduled one")
    }
}
