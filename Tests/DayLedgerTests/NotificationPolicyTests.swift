import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class NotificationPolicyTests: XCTestCase {
    private final class RecordingScheduler: NotificationScheduling {
        var undecided = false
        var scheduled: [(id: String, date: Date)] = []
        var delivered: [String] = []
        var cancelled: [String] = []

        func requestAuthorization() async -> Bool { true }
        func permissionIsUndecided() async -> Bool { undecided }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled.append((id, date)) }
        func deliver(id: String, title: String, body: String) async { delivered.append(id) }
        func cancel(id: String) { cancelled.append(id) }
    }

    /// A scheduler that leaves `permissionIsUndecided` to the protocol's default.
    private final class PlainScheduler: NotificationScheduling {
        func requestAuthorization() async -> Bool { true }
        func schedule(id: String, title: String, body: String, at date: Date) async {}
        func deliver(id: String, title: String, body: String) async {}
        func cancel(id: String) {}
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    /// July 2024; the 1st is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: 7, day: day, hour: hour, minute: minute))!
    }

    private func makePreferences() -> NotificationPreferences {
        NotificationPreferences(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
    }

    private let budgetAlert = NotificationRoute.budgetPrefix + "eatingOut"
    private let largeAlert = NotificationRoute.largePaymentPrefix + "ikea"
    private let reminder = NotificationRoute.renewalPrefix + "netflix|monthly"

    // MARK: - Quiet hours

    func testQuietHoursOverMidnight() {
        let quiet = QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60)
        XCTAssertFalse(quiet.contains(date(10, 21, 59), calendar: calendar))
        XCTAssertTrue(quiet.contains(date(10, 22), calendar: calendar), "The start is inside")
        XCTAssertTrue(quiet.contains(date(10, 23, 30), calendar: calendar))
        XCTAssertTrue(quiet.contains(date(11, 6, 59), calendar: calendar))
        XCTAssertFalse(quiet.contains(date(11, 7), calendar: calendar), "The end is outside")
        XCTAssertFalse(quiet.contains(date(11, 12), calendar: calendar))

        XCTAssertEqual(quiet.end(after: date(10, 23, 30), calendar: calendar), date(11, 7), "Before midnight: tomorrow morning")
        XCTAssertEqual(quiet.end(after: date(11, 2), calendar: calendar), date(11, 7), "After midnight: this morning")
    }

    func testQuietHoursWithinOneDay() {
        let quiet = QuietHours(startMinutes: 13 * 60, endMinutes: 14 * 60 + 30)
        XCTAssertFalse(quiet.contains(date(10, 12, 59), calendar: calendar))
        XCTAssertTrue(quiet.contains(date(10, 13), calendar: calendar))
        XCTAssertTrue(quiet.contains(date(10, 14, 29), calendar: calendar))
        XCTAssertFalse(quiet.contains(date(10, 14, 30), calendar: calendar))
        XCTAssertEqual(quiet.end(after: date(10, 13, 15), calendar: calendar), date(10, 14, 30))
    }

    func testTheSameStartAndEndIsNoQuietTime() {
        let quiet = QuietHours(startMinutes: 8 * 60, endMinutes: 8 * 60)
        XCTAssertFalse(quiet.contains(date(10, 8), calendar: calendar))
        XCTAssertFalse(quiet.contains(date(10, 20), calendar: calendar))
    }

    func testOutOfRangeMinutesAreClamped() {
        let quiet = QuietHours(startMinutes: -5, endMinutes: 5_000)
        XCTAssertEqual(quiet.startMinutes, 0)
        XCTAssertEqual(quiet.endMinutes, 24 * 60 - 1)
    }

    // MARK: - The policy

    func testDeliveryWaitsForQuietHoursToEnd() {
        let policy = NotificationPolicy(quietHours: QuietHours(startMinutes: 22 * 60, endMinutes: 7 * 60), weeklyAlertCap: nil)
        XCTAssertEqual(policy.deliveryDate(for: date(10, 15), calendar: calendar), date(10, 15), "Outside quiet hours: as asked")
        XCTAssertEqual(policy.deliveryDate(for: date(10, 23), calendar: calendar), date(11, 7))
        let off = NotificationPolicy(quietHours: nil, weeklyAlertCap: nil)
        XCTAssertEqual(off.deliveryDate(for: date(10, 23), calendar: calendar), date(10, 23), "Quiet hours off")
    }

    func testCapCountsAlertsOverSevenDays() {
        let policy = NotificationPolicy(quietHours: nil, weeklyAlertCap: 2)
        let now = date(10, 12)
        XCTAssertTrue(policy.allowsAlert(id: "c", at: now, log: [:]))
        XCTAssertTrue(policy.allowsAlert(id: "c", at: now, log: ["a": date(9, 12)]))
        XCTAssertFalse(policy.allowsAlert(id: "c", at: now, log: ["a": date(9, 12), "b": date(8, 12)]), "Two already this week")
        XCTAssertTrue(policy.allowsAlert(id: "c", at: now, log: ["a": date(9, 12), "b": date(3, 11)]), "One is more than a week old")
        XCTAssertTrue(policy.allowsAlert(id: "a", at: now, log: ["a": date(9, 12), "b": date(8, 12)]),
                      "The same alert again takes its old place")
        XCTAssertTrue(NotificationPolicy(quietHours: nil, weeklyAlertCap: nil)
            .allowsAlert(id: "c", at: now, log: ["a": date(9, 12), "b": date(8, 12)]), "No limit")
    }

    func testOldAlertsArePruned() {
        let log = ["old": date(2, 12), "recent": date(9, 12), "waiting": date(11, 7)]
        XCTAssertEqual(Set(NotificationPolicy.pruned(log, now: date(10, 12)).keys), ["recent", "waiting"])
    }

    func testKindComesFromTheNotificationID() {
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: DailySummaryService.notificationID), .summary)
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: WeeklySummaryService.notificationID), .summary)
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: reminder), .reminder)
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: TrialReminderService.notificationID), .reminder,
                       "Scheduled days ahead, so it mustn't hold a cap slot")
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: budgetAlert), .alert)
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: largeAlert), .alert)
    }

    // MARK: - Preferences

    func testPreferencesStartWithTheOldBehaviour() {
        let preferences = makePreferences()
        XCTAssertEqual(preferences.weeklySummaryWeekday, 1, "Sunday")
        XCTAssertEqual(preferences.weeklySummaryMinutes, 18 * 60)
        XCTAssertFalse(preferences.quietHoursEnabled)
        XCTAssertEqual(preferences.quietHoursStartMinutes, 22 * 60)
        XCTAssertEqual(preferences.quietHoursEndMinutes, 7 * 60)
        XCTAssertEqual(preferences.weeklyAlertCap, 0)
        XCTAssertEqual(preferences.policy, NotificationPolicy(quietHours: nil, weeklyAlertCap: nil), "Nothing held back at first")
        XCTAssertTrue(preferences.alertLog.isEmpty)
    }

    func testPreferencesAreKeptAndClamped() {
        let preferences = makePreferences()
        preferences.weeklySummaryWeekday = 6
        preferences.weeklySummaryMinutes = 9 * 60 + 30
        preferences.quietHoursEnabled = true
        preferences.quietHoursStartMinutes = 21 * 60
        preferences.quietHoursEndMinutes = 6 * 60
        preferences.weeklyAlertCap = 5
        preferences.alertLog = ["a": date(9, 12)]

        let again = NotificationPreferences(defaults: preferences.defaults)
        XCTAssertEqual(again.weeklySummaryWeekday, 6)
        XCTAssertEqual(again.weeklySummaryMinutes, 9 * 60 + 30)
        XCTAssertEqual(again.policy, NotificationPolicy(quietHours: QuietHours(startMinutes: 21 * 60, endMinutes: 6 * 60), weeklyAlertCap: 5))
        XCTAssertEqual(again.alertLog, ["a": date(9, 12)])

        preferences.defaults.set(9, forKey: NotificationPreferences.Keys.weeklySummaryWeekday)
        XCTAssertEqual(again.weeklySummaryWeekday, 1, "An unreadable day falls back to Sunday")
        preferences.weeklySummaryMinutes = 9_999
        XCTAssertEqual(again.weeklySummaryMinutes, 24 * 60 - 1)
        preferences.weeklyAlertCap = -3
        XCTAssertEqual(again.weeklyAlertCap, 0)
        preferences.quietHoursEnabled = false
        XCTAssertNil(again.policy.quietHours, "Chosen hours don't apply while switched off")
    }

    // MARK: - The scheduler

    func testAlertsInQuietHoursWaitUntilTheyEnd() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        var now = date(10, 23, 15)
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { now })

        await scheduler.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")
        XCTAssertTrue(base.delivered.isEmpty, "Not shown at night")
        XCTAssertEqual(base.scheduled.map(\.id), [budgetAlert])
        XCTAssertEqual(base.scheduled.first?.date, date(11, 7), "Shown when quiet hours end")

        now = date(11, 9)
        await scheduler.deliver(id: largeAlert, title: "Large payment", body: "£125.00 at IKEA.")
        XCTAssertEqual(base.delivered, [largeAlert], "Shown at once in the daytime")
    }

    func testSummariesComeAtTheChosenTimeEvenInQuietHours() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        preferences.weeklyAlertCap = 3
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 12) })

        await scheduler.schedule(id: DailySummaryService.notificationID, title: "Today's spending", body: "…", at: date(10, 22, 30))
        await scheduler.schedule(id: WeeklySummaryService.notificationID, title: "Your week", body: "…", at: date(14, 23))
        XCTAssertEqual(base.scheduled.map(\.date), [date(10, 22, 30), date(14, 23)])
        XCTAssertTrue(preferences.alertLog.isEmpty, "Summaries don't count towards the cap")
    }

    func testRemindersMoveOutOfQuietHoursAndFollowAChange() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        preferences.quietHoursStartMinutes = 17 * 60
        preferences.quietHoursEndMinutes = 19 * 60
        preferences.weeklyAlertCap = 3
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 12) })

        await scheduler.schedule(id: reminder, title: "Netflix", body: "Due tomorrow", at: date(12, 18))
        XCTAssertEqual(base.scheduled.last?.date, date(12, 19), "Moved to the end of quiet hours")
        XCTAssertTrue(preferences.alertLog.isEmpty, "Reminders the user asked for don't count towards the cap")

        preferences.quietHoursEnabled = false
        await scheduler.preferencesChanged()
        XCTAssertEqual(base.scheduled.count, 2)
        XCTAssertEqual(base.scheduled.last?.id, reminder)
        XCTAssertEqual(base.scheduled.last?.date, date(12, 18), "Back at the time it was asked for")

        scheduler.cancel(id: reminder)
        XCTAssertEqual(base.cancelled, [reminder])
        await scheduler.preferencesChanged()
        XCTAssertEqual(base.scheduled.count, 2, "A cancelled reminder isn't brought back")
    }

    func testAlertsStopAtTheWeeklyCapAndStartAgainAWeekLater() async {
        let preferences = makePreferences()
        preferences.weeklyAlertCap = 3
        let base = RecordingScheduler()
        var now = date(8, 12)
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { now })

        for (offset, name) in ["a", "b", "c", "d"].enumerated() {
            now = date(8 + offset, 12)
            await scheduler.deliver(id: NotificationRoute.largePaymentPrefix + name, title: "Large payment", body: name)
        }
        XCTAssertEqual(base.delivered.count, 3, "The fourth in a week isn't sent")
        XCTAssertFalse(base.delivered.contains(NotificationRoute.largePaymentPrefix + "d"))

        await scheduler.deliver(id: reminder, title: "Netflix", body: "Due tomorrow")
        XCTAssertEqual(base.delivered.last, reminder, "The cap is for alerts only")

        now = date(15, 13)
        await scheduler.deliver(id: NotificationRoute.largePaymentPrefix + "e", title: "Large payment", body: "e")
        XCTAssertEqual(base.delivered.last, NotificationRoute.largePaymentPrefix + "e", "The first one is over a week old by now")
        XCTAssertEqual(preferences.alertLog.count, 3, "Old entries are dropped as it goes")
    }

    func testAnAlertCancelledWhileWaitingGivesItsPlaceBack() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        preferences.weeklyAlertCap = 1
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 23) })

        await scheduler.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")
        await scheduler.deliver(id: largeAlert, title: "Large payment", body: "£125.00 at IKEA.")
        XCTAssertEqual(base.scheduled.map(\.id), [budgetAlert], "The cap is one")

        scheduler.cancel(id: budgetAlert)
        await scheduler.deliver(id: largeAlert, title: "Large payment", body: "£125.00 at IKEA.")
        XCTAssertEqual(base.scheduled.map(\.id), [budgetAlert, largeAlert])
    }

    func testHeldAlertsFollowAChangeToQuietHours() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        var now = date(10, 23)
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { now })

        await scheduler.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")
        XCTAssertEqual(base.scheduled.last?.date, date(11, 7))

        preferences.quietHoursEndMinutes = 9 * 60
        await scheduler.preferencesChanged()
        XCTAssertEqual(base.scheduled.count, 2)
        XCTAssertEqual(base.scheduled.last?.id, budgetAlert)
        XCTAssertEqual(base.scheduled.last?.date, date(11, 9), "Waits for the new end of quiet hours")
        XCTAssertEqual(preferences.alertLog[budgetAlert], date(11, 9))

        now = date(11, 1)
        preferences.quietHoursEnabled = false
        await scheduler.preferencesChanged()
        XCTAssertEqual(base.delivered, [budgetAlert], "Quiet hours switched off: shown now")
        await scheduler.preferencesChanged()
        XCTAssertEqual(base.delivered.count, 1, "Not shown twice")
    }

    func testHeldAlertsGoWhenTheirKindIsTurnedOff() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 23) })

        await scheduler.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")
        await scheduler.deliver(id: largeAlert, title: "Large payment", body: "£125.00 at IKEA.")
        scheduler.cancelHeldAlerts(withPrefix: NotificationRoute.largePaymentPrefix)
        XCTAssertEqual(base.cancelled, [largeAlert])
        XCTAssertEqual(Set(preferences.alertLog.keys), [budgetAlert])
    }

    func testTurningBudgetAlertsOffKeepsAHeldPaceAlert() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 23) })
        let paceAlert = PaceAlertService.notificationID(month: "2024-07")

        await scheduler.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")
        await scheduler.deliver(id: paceAlert, title: "Pace", body: "About £40.00 over")
        scheduler.cancelHeldAlerts(withPrefix: NotificationRoute.budgetPrefix, excluding: PaceAlertService.notificationPrefix)
        XCTAssertEqual(base.cancelled, [budgetAlert])
        XCTAssertEqual(Set(preferences.alertLog.keys), [paceAlert])
    }

    func testHeldAlertsAreCancelledWhenPreferencesAreWiped() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 23) })
        await scheduler.deliver(id: largeAlert, title: "Large payment", body: "£125.00 at IKEA.")

        // What "Delete all my data" does: every key goes, then the summaries are cancelled.
        for key in preferences.defaults.dictionaryRepresentation().keys { preferences.defaults.removeObject(forKey: key) }
        scheduler.cancel(id: DailySummaryService.notificationID)
        XCTAssertEqual(base.cancelled, [largeAlert, DailySummaryService.notificationID],
                       "The waiting alert, with the old figures, is removed too")
    }

    func testHeldAlertsAreFoundAgainAfterARelaunch() async {
        let preferences = makePreferences()
        preferences.quietHoursEnabled = true
        let base = RecordingScheduler()
        let first = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { self.date(10, 23) })
        await first.deliver(id: budgetAlert, title: "Budget", body: "Nearly there")

        let relaunched = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar,
                                                     now: { self.date(11, 1) })
        relaunched.cancelHeldAlerts(withPrefix: NotificationRoute.budgetPrefix)
        XCTAssertEqual(base.cancelled, [budgetAlert])
    }

    func testWithoutPreferencesSetNothingChanges() async {
        let base = RecordingScheduler()
        let scheduler = PolicyNotificationScheduler(base: base, preferences: makePreferences(), calendar: calendar,
                                                    now: { self.date(10, 23) })
        for index in 0..<12 {
            await scheduler.deliver(id: NotificationRoute.budgetPrefix + "\(index)", title: "Budget", body: "…")
        }
        XCTAssertEqual(base.delivered.count, 12)
        XCTAssertTrue(base.scheduled.isEmpty)
    }

    func testSampleDataKeepsItsSilentScheduler() {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        XCTAssertTrue(NotificationPolicy.scheduler(over: SilentNotificationScheduler(), defaults: defaults) is SilentNotificationScheduler)
        XCTAssertTrue(NotificationPolicy.scheduler(over: RecordingScheduler(), defaults: defaults) is PolicyNotificationScheduler)
    }

    // MARK: - The primer

    func testPrimerOnlyBeforeTheSystemPrompt() async {
        XCTAssertTrue(NotificationPrimer.shouldShow(enabling: true, permissionIsUndecided: true))
        XCTAssertFalse(NotificationPrimer.shouldShow(enabling: true, permissionIsUndecided: false), "Already answered")
        XCTAssertFalse(NotificationPrimer.shouldShow(enabling: false, permissionIsUndecided: true), "Turning one off")

        let base = RecordingScheduler()
        base.undecided = true
        let scheduler = PolicyNotificationScheduler(base: base, preferences: makePreferences())
        let undecided = await scheduler.permissionIsUndecided()
        XCTAssertTrue(undecided, "Asked of the scheduler underneath")
        let plain = await PlainScheduler().permissionIsUndecided()
        XCTAssertFalse(plain, "Schedulers that never prompt have nothing to prime")
    }
}

// MARK: - The weekly summary's day and time

@MainActor
final class WeeklySummaryTimeTests: XCTestCase {
    private final class FakeScheduler: NotificationScheduling {
        var scheduled: [(id: String, date: Date)] = []

        func requestAuthorization() async -> Bool { true }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled.append((id, date)) }
        func deliver(id: String, title: String, body: String) async {}
        func cancel(id: String) {}
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    /// July 2024; the 1st is a Monday.
    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: 7, day: day, hour: hour, minute: minute))!
    }

    func testDefaultsToSundayAtSix() throws {
        let plan = try XCTUnwrap(WeeklySummaryPlan.make(transactions: { _, _ in [] }, hasTransactions: true, now: date(10, 12),
                                                        calendar: calendar))
        XCTAssertEqual(plan.fireDate, date(14, 18))
    }

    func testComesOnTheChosenDayAndTime() throws {
        // Wednesday the 10th, asking for Fridays (weekday 6) at 09:30.
        let far = try XCTUnwrap(WeeklySummaryPlan.make(transactions: { _, _ in [] }, hasTransactions: true, now: date(10, 12),
                                                       weekday: 6, minutesAfterMidnight: 9 * 60 + 30, calendar: calendar))
        XCTAssertEqual(far.fireDate, date(12, 9, 30))
        XCTAssertEqual(far.body, "Tap to see how your week went.", "More than a day off: no figures yet")

        let passed = try XCTUnwrap(WeeklySummaryPlan.make(transactions: { _, _ in [] }, hasTransactions: true, now: date(12, 9, 30),
                                                          weekday: 6, minutesAfterMidnight: 9 * 60 + 30, calendar: calendar))
        XCTAssertEqual(passed.fireDate, date(19, 9, 30), "Once the time has come, next week's")
    }

    func testTheWeekIsTheSevenDaysEndingOnTheChosenDay() throws {
        var asked: [(Date, Date)] = []
        let plan = try XCTUnwrap(WeeklySummaryPlan.make(transactions: { from, to in
            asked.append((from, to))
            return []
        }, hasTransactions: true, now: date(11, 20), weekday: 6, minutesAfterMidnight: 9 * 60 + 30, calendar: calendar))
        XCTAssertEqual(plan.fireDate, date(12, 9, 30))
        XCTAssertEqual(asked.first?.0, date(6, 0), "Saturday the 6th")
        XCTAssertEqual(asked.first?.1, date(13, 0), "up to the end of Friday the 12th")
        XCTAssertEqual(asked.dropFirst().first?.0, calendar.date(from: DateComponents(year: 2024, month: 6, day: 29)),
                       "The seven days before, from Saturday 29 June")
        XCTAssertEqual(asked.dropFirst().first?.1, date(6, 0))
    }

    func testServiceUsesTheChosenDayAndTime() async throws {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let preferences = NotificationPreferences(defaults: defaults)
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([BankTransaction(id: "1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 3_000,
                                              direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: date(9, 12),
                                              hasTime: true, isPending: false)], refreshedAccountIDs: [])
        let scheduler = FakeScheduler()
        let service = WeeklySummaryService(settings: settings, repository: repository, scheduler: scheduler, calendar: calendar,
                                           preferences: preferences)
        settings.weeklySummaryEnabled = true

        await service.update(now: date(10, 12))
        XCTAssertEqual(scheduler.scheduled.last?.date, date(14, 18), "Sunday at 18:00 until a choice is made")

        preferences.weeklySummaryWeekday = 4
        preferences.weeklySummaryMinutes = 8 * 60 + 15
        await service.update(now: date(10, 12))
        XCTAssertEqual(scheduler.scheduled.count, 2, "Rescheduled for the new time")
        XCTAssertEqual(scheduler.scheduled.last?.date, date(17, 8, 15), "Next Wednesday: today's 08:15 has passed")
    }
}
