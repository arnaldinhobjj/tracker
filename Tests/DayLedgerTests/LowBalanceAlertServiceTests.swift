import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class LowBalanceAlertServiceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "LowBalanceAlertServiceTests.\(UUID().uuidString)")!
    }

    /// £`start` in the accounts, `bills` of regular payments before payday on 25 December.
    private func forecast(start: Int, bills: [Int] = [], pending: Int = 0, income: Int = 0,
                          payday: Date? = nil, days: Int = 10) -> PaydayForecast {
        let payday = payday ?? calendar.startOfDay(for: date(12, 25))
        return PaydayForecast(
            payday: payday, days: days, currency: "GBP", startMinor: start, balancesUpdatedAt: date(12, 15),
            payments: bills.enumerated().map { .init(merchant: "Bill \($0.offset)", category: .bills, amountMinor: $0.element,
                                                     date: calendar.startOfDay(for: date(12, 20))) },
            income: income > 0 ? [.init(merchant: "Rent in", category: .income, amountMinor: income,
                                        date: calendar.startOfDay(for: date(12, 18)))] : [],
            pendingNotInBalanceMinor: pending,
            spendLowMinor: 0, spendLikelyMinor: 0, spendHighMinor: 0, historyDays: 90, basis: .dailyAverage)
    }

    // MARK: The plan

    func testDueWhenBillsTakeTheBalanceBelowTheThreshold() throws {
        let plan = try XCTUnwrap(LowBalancePlan.make(forecast: forecast(start: 50_000, bills: [40_000, 15_000]),
                                                     thresholdMinor: 0, sentPayday: nil, now: date(12, 15), calendar: calendar))
        XCTAssertEqual(plan.leftMinor, -5_000)
        XCTAssertEqual(plan.payday, "2026-12-25")
        XCTAssertTrue(plan.body.contains("£50.00"), plan.body)
        XCTAssertTrue(plan.body.contains("short"), plan.body)
    }

    func testNotDueWhileEnoughIsLeft() {
        XCTAssertNil(LowBalancePlan.make(forecast: forecast(start: 50_000, bills: [40_000]), thresholdMinor: 0,
                                         sentPayday: nil, now: date(12, 15), calendar: calendar))
        // Exactly at the threshold isn't below it.
        XCTAssertNil(LowBalancePlan.make(forecast: forecast(start: 50_000, bills: [40_000]), thresholdMinor: 10_000,
                                         sentPayday: nil, now: date(12, 15), calendar: calendar))
    }

    func testAHigherThresholdWarnsWhileStillAboveZero() throws {
        let plan = try XCTUnwrap(LowBalancePlan.make(forecast: forecast(start: 50_000, bills: [40_000]), thresholdMinor: 20_000,
                                                     sentPayday: nil, now: date(12, 15), calendar: calendar))
        XCTAssertEqual(plan.leftMinor, 10_000)
        XCTAssertTrue(plan.body.contains("£100.00 is left"), plan.body)
    }

    func testPendingPaymentsCountButIncomeDoesNot() throws {
        // £500 - £100 pending - £350 bills = £50, below £100. The £1,000 coming in may be late, so isn't counted.
        let plan = try XCTUnwrap(LowBalancePlan.make(forecast: forecast(start: 50_000, bills: [35_000], pending: 10_000, income: 100_000),
                                                     thresholdMinor: 10_000, sentPayday: nil, now: date(12, 15), calendar: calendar))
        XCTAssertEqual(plan.leftMinor, 5_000)
    }

    func testOncePerPayday() {
        let low = forecast(start: 1_000, bills: [5_000])
        XCTAssertNil(LowBalancePlan.make(forecast: low, thresholdMinor: 0, sentPayday: "2026-12-25", now: date(12, 15), calendar: calendar))
        XCTAssertNotNil(LowBalancePlan.make(forecast: low, thresholdMinor: 0, sentPayday: "2026-11-25", now: date(12, 15), calendar: calendar))
    }

    func testNotOnPaydayItself() {
        let today = forecast(start: 1_000, bills: [5_000], payday: calendar.startOfDay(for: date(12, 15)), days: 0)
        XCTAssertNil(LowBalancePlan.make(forecast: today, thresholdMinor: 0, sentPayday: nil, now: date(12, 15), calendar: calendar))
    }

    func testClassedAsAnAlertThatOpensInsights() {
        let id = LowBalanceAlertService.notificationID(payday: "2026-12-25")
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: id), .alert)
        guard case .insights = NotificationRoute.destination(forNotificationID: id) else {
            return XCTFail("Should open Insights")
        }
    }

    // MARK: The service

    private func makeService(scheduler: RecordingScheduler, defaults: UserDefaults, forecast: PaydayForecast?,
                             isSampleData: Bool = false) -> LowBalanceAlertService {
        let now = date(12, 15, 12)
        return LowBalanceAlertService(forecast: { forecast }, scheduler: scheduler, defaults: defaults, isSampleData: isSampleData,
                                      calendar: calendar, now: { now })
    }

    func testOffUntilSwitchedOn() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler, defaults: makeDefaults(), forecast: forecast(start: 1_000, bills: [5_000]))
        XCTAssertFalse(service.settings.isEnabled)
        XCTAssertEqual(service.settings.thresholdMinor, 0)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }

    func testSwitchingOnSendsItOncePerPayPeriod() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let service = makeService(scheduler: scheduler, defaults: defaults, forecast: forecast(start: 1_000, bills: [5_000]))
        let isOn = await service.setEnabled(true)
        XCTAssertTrue(isOn)
        XCTAssertEqual(scheduler.delivered.map(\.id), [LowBalanceAlertService.notificationID(payday: "2026-12-25")])
        await service.check()
        XCTAssertEqual(scheduler.delivered.count, 1, "Once per pay period")
        XCTAssertEqual(LowBalanceAlertSettings(defaults: defaults).sentPayday, "2026-12-25")
    }

    func testRaisingTheThresholdLooksAgain() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler, defaults: makeDefaults(), forecast: forecast(start: 50_000, bills: [40_000]))
        await service.setEnabled(true)
        XCTAssertTrue(scheduler.delivered.isEmpty, "£100 left is above £0")
        await service.setThreshold(20_000)
        XCTAssertEqual(scheduler.delivered.count, 1)
        XCTAssertEqual(service.settings.thresholdMinor, 20_000)
    }

    func testRefusedPermissionLeavesItOff() async {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false
        let service = makeService(scheduler: scheduler, defaults: makeDefaults(), forecast: forecast(start: 1_000, bills: [5_000]))
        let isOn = await service.setEnabled(true)
        XCTAssertFalse(isOn)
        XCTAssertFalse(service.settings.isEnabled)
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }

    func testNothingWithoutAForecastOrForSampleData() async {
        let none = RecordingScheduler()
        await makeService(scheduler: none, defaults: makeDefaults(), forecast: nil).setEnabled(true)
        XCTAssertTrue(none.delivered.isEmpty)

        let sample = RecordingScheduler()
        let service = makeService(scheduler: sample, defaults: makeDefaults(), forecast: forecast(start: 1_000, bills: [5_000]),
                                  isSampleData: true)
        await service.setEnabled(true)
        await service.check()
        XCTAssertTrue(sample.delivered.isEmpty)
    }

    private final class RecordingScheduler: NotificationScheduling {
        var grantsAuthorization = true
        var delivered: [(id: String, title: String, body: String)] = []

        func requestAuthorization() async -> Bool { grantsAuthorization }
        func permissionIsUndecided() async -> Bool { false }
        func schedule(id: String, title: String, body: String, at date: Date) async {}
        func deliver(id: String, title: String, body: String) async { delivered.append((id, title, body)) }
        func cancel(id: String) {}
    }
}
