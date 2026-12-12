import AccountKit
import XCTest
@testable import DayLedger

@MainActor
final class TrialReminderServiceTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    /// The moment the one-week trial starts.
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var converts: Date { start.addingTimeInterval(7 * day) }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func trial(autoRenew: Bool? = true, expiresAt: Date? = nil) -> Entitlement {
        Entitlement(active: true, status: .trial, expiresAt: expiresAt ?? converts, isTrial: true,
                    productId: ProPlan.yearly.productID, autoRenew: autoRenew)
    }

    private func paid() -> Entitlement {
        Entitlement(active: true, status: .active, expiresAt: start.addingTimeInterval(365 * day), isTrial: false,
                    productId: ProPlan.yearly.productID, autoRenew: true)
    }

    private func makeDefaults() -> UserDefaults {
        let name = "TrialReminderServiceTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        return defaults
    }

    private func makeService(scheduler: RecordingScheduler, defaults: UserDefaults? = nil) -> TrialReminderService {
        TrialReminderService(defaults: defaults ?? makeDefaults(), scheduler: scheduler, calendar: calendar, now: { [start] in start })
    }

    // MARK: The plan

    func testReminderIsTwoDaysBeforeAOneWeekTrialConverts() throws {
        let plan = try XCTUnwrap(TrialReminderPlan.make(for: trial(), now: start, calendar: calendar))
        // Day 5 of 7.
        XCTAssertEqual(plan.fireDate, start.addingTimeInterval(5 * day))
        XCTAssertFalse(plan.title.isEmpty)
        XCTAssertFalse(plan.body.isEmpty)
    }

    func testTrialThatMayStillRenewIsRemindedWhenTheServerDidNotSay() {
        XCTAssertNotNil(TrialReminderPlan.make(for: trial(autoRenew: nil), now: start, calendar: calendar))
    }

    func testTrialMarkedOnlyByItsStatusIsReminded() {
        var entitlement = trial()
        entitlement.isTrial = false
        XCTAssertNotNil(TrialReminderPlan.make(for: entitlement, now: start, calendar: calendar))
    }

    func testNoReminderForACancelledTrial() {
        XCTAssertNil(TrialReminderPlan.make(for: trial(autoRenew: false), now: start, calendar: calendar))
    }

    func testNoReminderWithoutATrial() {
        XCTAssertNil(TrialReminderPlan.make(for: paid(), now: start, calendar: calendar))
        XCTAssertNil(TrialReminderPlan.make(for: .none, now: start, calendar: calendar))
    }

    func testNoReminderOnceItsMomentHasPassed() {
        // Less than two days to go.
        XCTAssertNil(TrialReminderPlan.make(for: trial(), now: start.addingTimeInterval(5 * day), calendar: calendar))
        XCTAssertNil(TrialReminderPlan.make(for: trial(), now: start.addingTimeInterval(6 * day), calendar: calendar))
        // The trial is over.
        XCTAssertNil(TrialReminderPlan.make(for: trial(), now: start.addingTimeInterval(8 * day), calendar: calendar))
    }

    func testNoReminderForATrialWithoutAnEndDate() {
        var entitlement = trial()
        entitlement.expiresAt = nil
        XCTAssertNil(TrialReminderPlan.make(for: entitlement, now: start, calendar: calendar))
    }

    // MARK: Scheduling

    func testStartingATrialSchedulesOneReminder() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)

        await service.update(for: trial())
        // The same answer again (every refresh) doesn't schedule it twice.
        await service.update(for: trial())

        XCTAssertEqual(scheduler.scheduled.count, 1)
        XCTAssertEqual(scheduler.scheduled.first?.id, TrialReminderService.notificationID)
        XCTAssertEqual(scheduler.scheduled.first?.date, start.addingTimeInterval(5 * day))
        XCTAssertEqual(scheduler.pending, [TrialReminderService.notificationID])
    }

    func testCancellingTheTrialRemovesTheReminder() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)
        await service.update(for: trial())

        await service.update(for: trial(autoRenew: false))

        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testTurningTheTrialBackOnSchedulesItAgain() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)
        await service.update(for: trial())
        await service.update(for: trial(autoRenew: false))

        await service.update(for: trial())

        XCTAssertEqual(scheduler.pending, [TrialReminderService.notificationID])
        XCTAssertEqual(scheduler.scheduled.count, 2)
    }

    func testConvertingToPaidRemovesTheReminder() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)
        await service.update(for: trial())

        await service.update(for: paid())

        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testAReminderLeftFromAnEarlierLaunchIsRemovedToo() async {
        let scheduler = RecordingScheduler()
        scheduler.pending = [TrialReminderService.notificationID]

        await makeService(scheduler: scheduler).update(for: trial(autoRenew: false))

        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testTurningItOffRemovesTheReminderAndKeepsItOff() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let service = makeService(scheduler: scheduler, defaults: defaults)
        XCTAssertTrue(service.isEnabled, "On unless the user turns it off")
        await service.update(for: trial())

        let isOn = await service.setEnabled(false)

        XCTAssertFalse(isOn)
        XCTAssertTrue(scheduler.pending.isEmpty)
        // Later refreshes, and the next launch, leave it off.
        await service.update(for: trial())
        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertFalse(makeService(scheduler: scheduler, defaults: defaults).isEnabled)
        XCTAssertEqual(defaults.object(forKey: TrialReminderSettings.enabledKey) as? Bool, false)
    }

    func testTurningItBackOnSchedulesTheRunningTrial() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)
        await service.update(for: trial())
        await service.setEnabled(false)

        await service.setEnabled(true)

        XCTAssertEqual(scheduler.pending, [TrialReminderService.notificationID])
    }

    func testNothingIsScheduledWithoutPermission() async {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false

        await makeService(scheduler: scheduler).update(for: trial())

        XCTAssertTrue(scheduler.scheduled.isEmpty)
        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testPermissionIsOnlyAskedForWhenThereIsATrialToRemindAbout() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)

        await service.update(for: paid())
        await service.update(for: .none)

        XCTAssertEqual(scheduler.authorizationRequests, 0)
    }

    func testSigningOutRemovesTheReminder() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)
        await service.update(for: trial())

        service.forget()
        // Switching the reminder on afterwards has no trial to go by.
        await service.setEnabled(true)

        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testChangesArrivingTogetherEndWithTheNewestOne() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler)

        // What a launch does: the cached trial first, then the server's answer that it was cancelled.
        service.entitlementChanged(trial())
        service.entitlementChanged(trial(autoRenew: false))
        await service.worker?.value

        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertNil(service.worker)

        service.entitlementChanged(trial(autoRenew: false))
        service.entitlementChanged(trial())
        await service.worker?.value

        XCTAssertEqual(scheduler.pending, [TrialReminderService.notificationID])
    }

    // MARK: The subscription manager

    func testSubscriptionManagerOutsideLiveModeNeverSchedules() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        for mode in [SubscriptionManager.Mode.alwaysEntitled, .disabled] {
            let manager = SubscriptionManager(mode: mode, rest: nil, defaults: defaults)
            let service = makeService(scheduler: scheduler, defaults: defaults)
            manager.trialReminder = service
            manager.setUser(UUID())
            await manager.refreshEntitlement()
            await service.worker?.value
        }
        XCTAssertTrue(scheduler.scheduled.isEmpty)
        XCTAssertEqual(scheduler.authorizationRequests, 0)
    }

    private final class RecordingScheduler: NotificationScheduling {
        var grantsAuthorization = true
        var authorizationRequests = 0
        var scheduled: [(id: String, title: String, body: String, date: Date)] = []
        /// Identifiers the system would still deliver.
        var pending: Set<String> = []

        func requestAuthorization() async -> Bool {
            authorizationRequests += 1
            return grantsAuthorization
        }

        func schedule(id: String, title: String, body: String, at date: Date) async {
            scheduled.append((id, title, body, date))
            pending.insert(id)
        }

        func deliver(id: String, title: String, body: String) async {}

        func cancel(id: String) { pending.remove(id) }
    }
}
