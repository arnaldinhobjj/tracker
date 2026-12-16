import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class PaceAlertServiceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "PaceAlertServiceTests.\(UUID().uuidString)")!
    }

    /// £300 of groceries budget with `spent` spent by `now`.
    private func statuses(spent: Int, limit: Int = 30_000, rolledOver: Int = 0) -> [BudgetStatus] {
        [BudgetStatus(category: .groceries, limitMinor: limit, spentMinor: spent, rolledOverMinor: rolledOver)]
    }

    // MARK: The plan

    func testDueWhenBudgetedSpendingIsOnTrackToEndOver() throws {
        let now = date(12, 15)
        let plan = try XCTUnwrap(PaceAlertPlan.make(statuses: statuses(spent: 20_000), now: now, sentMonth: nil, calendar: calendar))
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        XCTAssertEqual(plan.overMinor, BudgetCalculator.projectedAgainstBudgetsMinor(statuses(spent: 20_000), month: month, now: now),
                       "The same figure as the Budgets page")
        XCTAssertGreaterThan(plan.overMinor, 0)
        XCTAssertEqual(plan.month, "2026-12")
        XCTAssertTrue(plan.body.contains(MoneyFormatting.string(minorUnits: plan.overMinor)))
    }

    func testNotDueWhenOnTrackToEndUnder() {
        // Half the month gone, a third spent.
        XCTAssertNil(PaceAlertPlan.make(statuses: statuses(spent: 10_000), now: date(12, 15), sentMonth: nil, calendar: calendar))
    }

    func testNotDueForLessThanAPoundOver() {
        // 30 days of November: £150 spent by noon on the 16th (15.5 days) projects £290.32 against £290.
        let now = date(11, 16)
        let small = statuses(spent: 15_000, limit: 29_000)
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        let over = BudgetCalculator.projectedAgainstBudgetsMinor(small, month: month, now: now)
        XCTAssertNotNil(over)
        XCTAssertLessThan(over ?? 0, PaceAlertPlan.minimumOverMinor)
        XCTAssertGreaterThan(over ?? 0, 0)
        XCTAssertNil(PaceAlertPlan.make(statuses: small, now: now, sentMonth: nil, calendar: calendar))
    }

    func testOnlyBetweenTheTenthAndTheTwentyFifth() {
        let heavy = statuses(spent: 29_000)
        XCTAssertNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 9, 23), sentMonth: nil, calendar: calendar))
        XCTAssertNotNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 10, 0), sentMonth: nil, calendar: calendar))
        XCTAssertNotNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 25, 23), sentMonth: nil, calendar: calendar))
        XCTAssertNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 26, 0), sentMonth: nil, calendar: calendar))
    }

    func testOnceAMonth() {
        let heavy = statuses(spent: 29_000)
        XCTAssertNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 20), sentMonth: "2026-12", calendar: calendar))
        XCTAssertNotNil(PaceAlertPlan.make(statuses: heavy, now: date(12, 20), sentMonth: "2026-11", calendar: calendar))
    }

    func testNotDueWithoutBudgets() {
        XCTAssertNil(PaceAlertPlan.make(statuses: [], now: date(12, 15), sentMonth: nil, calendar: calendar))
    }

    func testRolloverRaisesTheLimit() {
        // £200 spent by mid-month projects over £300, but £150 left over from last month covers it.
        XCTAssertNotNil(PaceAlertPlan.make(statuses: statuses(spent: 20_000), now: date(12, 15), sentMonth: nil, calendar: calendar))
        XCTAssertNil(PaceAlertPlan.make(statuses: statuses(spent: 20_000, limit: 45_000, rolledOver: 15_000), now: date(12, 15),
                                        sentMonth: nil, calendar: calendar))
    }

    func testClassedAsAnAlertThatOpensBudgets() {
        let id = PaceAlertService.notificationID(month: "2026-12")
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: id), .alert)
        guard case .budgets(nil) = NotificationRoute.destination(forNotificationID: id) else {
            return XCTFail("Should open Budgets, with no one category picked")
        }
        XCTAssertEqual(NotificationRoute.categoryIdentifier(forNotificationID: id), NotificationRoute.budgetCategoryID)
    }

    // MARK: The service

    private func makeService(scheduler: RecordingScheduler, defaults: UserDefaults, now: Date, spentMinor: Int = 25_000,
                             isSampleData: Bool = false) throws -> PaceAlertService {
        let settings = AppSettings(defaults: defaults)
        settings.categoryBudgets = [.groceries: 30_000]
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([BankTransaction(id: "1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: spentMinor,
                                              direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: date(12, 3),
                                              hasTime: true, isPending: false)], refreshedAccountIDs: [], now: now)
        return PaceAlertService(appSettings: settings, repository: repository, scheduler: scheduler, defaults: defaults,
                                isSampleData: isSampleData, calendar: calendar, now: { now })
    }

    func testOffUntilSwitchedOn() async throws {
        let scheduler = RecordingScheduler()
        let service = try makeService(scheduler: scheduler, defaults: makeDefaults(), now: date(12, 15))
        XCTAssertFalse(service.settings.isEnabled)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }

    func testSwitchingOnSendsItOnceThisMonth() async throws {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let service = try makeService(scheduler: scheduler, defaults: defaults, now: date(12, 15))
        let isOn = await service.setEnabled(true)
        XCTAssertTrue(isOn)
        XCTAssertEqual(scheduler.delivered.map(\.id), [PaceAlertService.notificationID(month: "2026-12")])
        XCTAssertTrue(scheduler.delivered.first?.body.contains("over their budgets") ?? false)

        await service.check()
        XCTAssertEqual(scheduler.delivered.count, 1, "Once a month")
        XCTAssertEqual(PaceAlertSettings(defaults: defaults).sentMonth, "2026-12")
    }

    func testRefusedPermissionLeavesItOff() async throws {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false
        let service = try makeService(scheduler: scheduler, defaults: makeDefaults(), now: date(12, 15))
        let isOn = await service.setEnabled(true)
        XCTAssertFalse(isOn)
        XCTAssertFalse(service.settings.isEnabled)
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }

    func testNothingWhenUnderBudgetOrOutsideTheWindow() async throws {
        let under = RecordingScheduler()
        let underService = try makeService(scheduler: under, defaults: makeDefaults(), now: date(12, 15), spentMinor: 5_000)
        await underService.setEnabled(true)
        XCTAssertTrue(under.delivered.isEmpty)

        let early = RecordingScheduler()
        let earlyService = try makeService(scheduler: early, defaults: makeDefaults(), now: date(12, 5))
        await earlyService.setEnabled(true)
        XCTAssertTrue(early.delivered.isEmpty)
    }

    func testNeverForSampleData() async throws {
        let scheduler = RecordingScheduler()
        let service = try makeService(scheduler: scheduler, defaults: makeDefaults(), now: date(12, 15), isSampleData: true)
        await service.setEnabled(true)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty)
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
