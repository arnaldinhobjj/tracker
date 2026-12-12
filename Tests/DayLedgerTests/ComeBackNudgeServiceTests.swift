import XCTest
@testable import DayLedger

@MainActor
final class ComeBackNudgeServiceTests: XCTestCase {
    private final class RecordingScheduler: NotificationScheduling {
        var authorized = true
        var authorizationRequests = 0
        private(set) var delivered: [String] = []
        private(set) var scheduled: [(id: String, date: Date)] = []
        private(set) var cancelled: [String] = []

        func requestAuthorization() async -> Bool {
            authorizationRequests += 1
            return authorized
        }

        func schedule(id: String, title: String, body: String, at date: Date) async {
            scheduled.append((id, date))
        }

        func deliver(id: String, title: String, body: String) async {
            delivered.append(id)
        }

        func cancel(id: String) {
            cancelled.append(id)
        }
    }

    /// A clock the test moves by hand.
    private final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    private let day = ComeBackNudgePlan.day
    /// 12:00 UTC, the last time the app was open.
    private let opened = Date(timeIntervalSince1970: 1_800_014_400)
    private let weekID = ComeBackNudgeService.weekNotificationID
    private let threeWeeksID = ComeBackNudgeService.threeWeeksNotificationID

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "ComeBackNudgeServiceTests.\(UUID().uuidString)")!
    }

    /// A service whose app was last opened at `opened`.
    private func makeService(scheduler: NotificationScheduling, defaults: UserDefaults? = nil, clock: Clock) -> ComeBackNudgeService {
        let service = ComeBackNudgeService(defaults: defaults ?? makeDefaults(), scheduler: scheduler, now: { clock.now })
        service.appOpened()
        return service
    }

    // MARK: The plan

    func testNothingIsDueBeforeSevenDays() {
        XCTAssertNil(ComeBackNudgePlan.due(lastOpened: opened, sent: 0, now: opened))
        XCTAssertNil(ComeBackNudgePlan.due(lastOpened: opened, sent: 0, now: opened.addingTimeInterval(7 * day - 1)))
    }

    func testFirstNudgeIsDueAfterSevenDays() {
        XCTAssertEqual(ComeBackNudgePlan.due(lastOpened: opened, sent: 0, now: opened.addingTimeInterval(7 * day)), .week)
        XCTAssertEqual(ComeBackNudgePlan.due(lastOpened: opened, sent: 0, now: opened.addingTimeInterval(20 * day)), .week)
    }

    func testFirstNudgeIsNotRepeated() {
        XCTAssertNil(ComeBackNudgePlan.due(lastOpened: opened, sent: 1, now: opened.addingTimeInterval(20 * day)))
    }

    func testLastNudgeIsDueAfterTwentyOneDays() {
        XCTAssertEqual(ComeBackNudgePlan.due(lastOpened: opened, sent: 1, now: opened.addingTimeInterval(21 * day)), .threeWeeks)
    }

    func testSomeoneFirstCheckedAfterThreeWeeksGetsOnlyTheLastNudge() {
        XCTAssertEqual(ComeBackNudgePlan.due(lastOpened: opened, sent: 0, now: opened.addingTimeInterval(30 * day)), .threeWeeks)
    }

    func testNothingIsEverDueAfterTheLastNudge() {
        XCTAssertNil(ComeBackNudgePlan.due(lastOpened: opened, sent: 2, now: opened.addingTimeInterval(21 * day)))
        XCTAssertNil(ComeBackNudgePlan.due(lastOpened: opened, sent: 2, now: opened.addingTimeInterval(400 * day)))
    }

    func testEachNudgeHasItsOwnWords() {
        for stage in ComeBackNudgePlan.Stage.allCases {
            XCTAssertFalse(stage.title.isEmpty)
            XCTAssertFalse(stage.body.isEmpty)
        }
        XCTAssertNotEqual(ComeBackNudgePlan.Stage.week.notificationID, ComeBackNudgePlan.Stage.threeWeeks.notificationID)
        XCTAssertNotEqual(ComeBackNudgePlan.Stage.week.body, ComeBackNudgePlan.Stage.threeWeeks.body)
    }

    // MARK: The service

    func testOneNudgeAfterAWeekOneAfterThreeThenNothing() async {
        let scheduler = RecordingScheduler()
        let clock = Clock(opened)
        let service = makeService(scheduler: scheduler, clock: clock)

        clock.now = opened.addingTimeInterval(6 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [])

        clock.now = opened.addingTimeInterval(7 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID])

        // Background runs keep coming; nothing more until day 21.
        clock.now = opened.addingTimeInterval(8 * day)
        await service.checkInBackground()
        clock.now = opened.addingTimeInterval(20 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID])

        clock.now = opened.addingTimeInterval(21 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID, threeWeeksID])

        clock.now = opened.addingTimeInterval(22 * day)
        await service.checkInBackground()
        clock.now = opened.addingTimeInterval(365 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID, threeWeeksID])
    }

    func testOpeningTheAppStartsTheCountAgain() async {
        let scheduler = RecordingScheduler()
        let clock = Clock(opened)
        let service = makeService(scheduler: scheduler, clock: clock)

        clock.now = opened.addingTimeInterval(7 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID])

        // Opened on day 10: the next nudge is a week after that, and it is the first one again.
        clock.now = opened.addingTimeInterval(10 * day)
        service.appOpened()
        clock.now = opened.addingTimeInterval(16 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID])
        clock.now = opened.addingTimeInterval(17 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID, weekID])
    }

    func testOpeningTheAppRemovesANudgeThatIsStillWaiting() {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler, clock: Clock(opened))
        service.appOpened()
        XCTAssertTrue(scheduler.cancelled.contains(weekID))
        XCTAssertTrue(scheduler.cancelled.contains(threeWeeksID))
    }

    func testNothingIsSentWhileSwitchedOff() async {
        let scheduler = RecordingScheduler()
        let clock = Clock(opened)
        let service = makeService(scheduler: scheduler, clock: clock)
        await service.setEnabled(false)
        XCTAssertFalse(service.isEnabled)

        clock.now = opened.addingTimeInterval(30 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [])
    }

    func testNudgesAreOnUntilSwitchedOffAndTheChoiceIsKept() async {
        let defaults = makeDefaults()
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler, defaults: defaults, clock: Clock(opened))
        XCTAssertTrue(service.isEnabled)
        // Being on by default never brings up the permission prompt.
        XCTAssertEqual(scheduler.authorizationRequests, 0)

        await service.setEnabled(false)
        XCTAssertFalse(ComeBackNudgeService(defaults: defaults, scheduler: scheduler).isEnabled)
    }

    func testSwitchingOnAsksForPermissionAndStaysOffWhenRefused() async {
        let scheduler = RecordingScheduler()
        let service = makeService(scheduler: scheduler, clock: Clock(opened))
        await service.setEnabled(false)

        scheduler.authorized = false
        let refused = await service.setEnabled(true)
        XCTAssertFalse(refused)
        XCTAssertFalse(service.isEnabled)

        scheduler.authorized = true
        let allowed = await service.setEnabled(true)
        XCTAssertTrue(allowed)
        XCTAssertTrue(service.isEnabled)
        XCTAssertEqual(scheduler.authorizationRequests, 2)
    }

    func testCountStartsFromTheFirstBackgroundRunWhenTheAppWasNeverRecordedAsOpen() async {
        let scheduler = RecordingScheduler()
        let clock = Clock(opened)
        // No `appOpened()`: after "Delete all my data", or a first run in the background.
        let service = ComeBackNudgeService(defaults: makeDefaults(), scheduler: scheduler, now: { clock.now })
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [])

        clock.now = opened.addingTimeInterval(7 * day)
        await service.checkInBackground()
        XCTAssertEqual(scheduler.delivered, [weekID])
    }

    // MARK: Quiet hours and the weekly cap

    private func makePolicyScheduler(base: RecordingScheduler, defaults: UserDefaults, clock: Clock) -> PolicyNotificationScheduler {
        PolicyNotificationScheduler(base: base, preferences: NotificationPreferences(defaults: defaults), calendar: calendar,
                                    now: { clock.now })
    }

    func testNudgeWaitsForQuietHoursToEnd() async {
        let defaults = makeDefaults()
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.quietHoursEnabled = true
        preferences.quietHoursStartMinutes = 22 * 60
        preferences.quietHoursEndMinutes = 7 * 60
        let base = RecordingScheduler()
        let clock = Clock(opened)
        let service = makeService(scheduler: makePolicyScheduler(base: base, defaults: defaults, clock: clock), defaults: defaults, clock: clock)

        // 23:00 UTC on day 7: inside quiet hours.
        clock.now = opened.addingTimeInterval(7 * day + 11 * 3600)
        let sent = await service.checkInBackground()
        XCTAssertEqual(sent, .week)
        XCTAssertEqual(base.delivered, [])
        XCTAssertEqual(base.scheduled.map(\.id), [weekID])
        // Shown at 07:00 the next morning.
        XCTAssertEqual(base.scheduled.first?.date, opened.addingTimeInterval(7 * day + 19 * 3600))

        // It counts as sent: the next background run doesn't send it again.
        clock.now = opened.addingTimeInterval(8 * day)
        await service.checkInBackground()
        XCTAssertEqual(base.scheduled.count, 1)
        XCTAssertEqual(base.delivered, [])
    }

    func testNudgeIsHeldBackByTheWeeklyCapAndTriedAgainLater() async {
        let defaults = makeDefaults()
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.weeklyAlertCap = 1
        let base = RecordingScheduler()
        let clock = Clock(opened)
        let policy = makePolicyScheduler(base: base, defaults: defaults, clock: clock)
        let service = makeService(scheduler: policy, defaults: defaults, clock: clock)

        // A budget alert on day 6 uses the week's one alert.
        clock.now = opened.addingTimeInterval(6 * day)
        await policy.deliver(id: NotificationRoute.budgetPrefix + "2027-01|groceries|over", title: "Budget", body: "Over")
        XCTAssertEqual(base.delivered.count, 1)

        clock.now = opened.addingTimeInterval(7 * day)
        let dropped = await service.checkInBackground()
        XCTAssertNil(dropped)
        XCTAssertEqual(base.delivered.count, 1)

        // A week after the budget alert there is room again.
        clock.now = opened.addingTimeInterval(13 * day + 60)
        let sent = await service.checkInBackground()
        XCTAssertEqual(sent, .week)
        XCTAssertEqual(base.delivered.last, weekID)
    }

    func testNudgeCountsTowardsTheWeeklyCap() async {
        let defaults = makeDefaults()
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.weeklyAlertCap = 1
        let base = RecordingScheduler()
        let clock = Clock(opened)
        let policy = makePolicyScheduler(base: base, defaults: defaults, clock: clock)
        let service = makeService(scheduler: policy, defaults: defaults, clock: clock)

        clock.now = opened.addingTimeInterval(7 * day)
        await service.checkInBackground()
        XCTAssertEqual(base.delivered, [weekID])

        clock.now = opened.addingTimeInterval(8 * day)
        await policy.deliver(id: NotificationRoute.budgetPrefix + "2027-01|groceries|over", title: "Budget", body: "Over")
        XCTAssertEqual(base.delivered, [weekID])
    }

    func testComeBackNudgesFollowTheRulesForAlerts() {
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: weekID), .alert)
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: threeWeeksID), .alert)
    }

    func testSampleDataStaysSilent() async {
        let defaults = makeDefaults()
        let scheduler = NotificationPolicy.scheduler(over: SilentNotificationScheduler(), defaults: defaults)
        XCTAssertTrue(scheduler is SilentNotificationScheduler)
        let clock = Clock(opened)
        let service = makeService(scheduler: scheduler, defaults: defaults, clock: clock)
        clock.now = opened.addingTimeInterval(7 * day)
        await service.checkInBackground()
        XCTAssertTrue(NotificationPreferences(defaults: defaults).alertLog.isEmpty)
    }
}
