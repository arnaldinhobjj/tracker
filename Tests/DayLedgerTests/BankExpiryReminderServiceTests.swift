import BankKit
import XCTest
@testable import DayLedger

@MainActor
final class BankExpiryReminderServiceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    /// Connected on 1 March at 15:00, so access runs out on 30 May and the warning is due on 23 May.
    private var connectedAt: Date { date(3, 1, 15) }
    private var warningDate: Date { date(5, 23, 10) }

    private func connection(id: String = "c1", name: String = "Monzo", connectedAt: Date? = nil,
                            needsReconnect: Bool = false) -> BankConnection {
        BankConnection(id: id, providerName: name, providerID: id, connectedAt: connectedAt ?? self.connectedAt,
                       needsReconnect: needsReconnect)
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "BankExpiryReminderServiceTests.\(UUID().uuidString)")!
    }

    private func makeService(bank: StubBank, scheduler: RecordingScheduler, defaults: UserDefaults? = nil,
                             now: Date? = nil) -> BankExpiryReminderService {
        let now = now ?? connectedAt
        return BankExpiryReminderService(bank: bank, defaults: defaults ?? makeDefaults(), scheduler: scheduler,
                                         calendar: calendar, now: { now })
    }

    private func id(_ connectionID: String = "c1") -> String {
        BankExpiryReminderService.notificationID(connectionID: connectionID)
    }

    // MARK: The plan

    func testWarningIsAtTenAWeekBeforeAccessRunsOut() throws {
        let plan = try XCTUnwrap(BankExpiryReminderPlan.make(for: connection(), now: connectedAt, calendar: calendar))
        XCTAssertEqual(plan.fireDate, warningDate)
        XCTAssertTrue(plan.title.contains("Monzo"))
        XCTAssertTrue(plan.body.contains("Monzo"))
        XCTAssertTrue(plan.body.contains("30"), "Names the day access runs out")
    }

    func testNoWarningOnceItsTimeHasPassed() {
        XCTAssertNotNil(BankExpiryReminderPlan.make(for: connection(), now: date(5, 23, 9), calendar: calendar))
        XCTAssertNil(BankExpiryReminderPlan.make(for: connection(), now: warningDate, calendar: calendar))
        XCTAssertNil(BankExpiryReminderPlan.make(for: connection(), now: date(6, 15), calendar: calendar))
    }

    func testNoWarningForABankThatAlreadyNeedsReconnecting() {
        XCTAssertNil(BankExpiryReminderPlan.make(for: connection(needsReconnect: true), now: connectedAt, calendar: calendar))
    }

    // MARK: The countdown

    func testCountdownCountsDownToTheDayAccessRunsOut() {
        XCTAssertEqual(BankAccessCountdown.daysLeft(for: connection(), now: connectedAt, calendar: calendar), 90)
        XCTAssertEqual(BankAccessCountdown.daysLeft(for: connection(), now: date(5, 29), calendar: calendar), 1)
        XCTAssertEqual(BankAccessCountdown.daysLeft(for: connection(), now: date(5, 30, 1), calendar: calendar), 0)
    }

    func testNoCountdownOnceAccessHasGone() {
        XCTAssertNil(BankAccessCountdown.daysLeft(for: connection(), now: date(5, 31), calendar: calendar))
        XCTAssertNil(BankAccessCountdown.daysLeft(for: connection(needsReconnect: true), now: connectedAt, calendar: calendar))
    }

    func testCountdownIsHighlightedInTheLastWeek() {
        XCTAssertFalse(BankAccessCountdown.isSoon(daysLeft: 8))
        XCTAssertTrue(BankAccessCountdown.isSoon(daysLeft: 7))
        XCTAssertTrue(BankAccessCountdown.isSoon(daysLeft: 0))
    }

    func testCountdownWording() {
        XCTAssertEqual(BankAccessCountdown.text(daysLeft: 0), "Access expires today")
        XCTAssertEqual(BankAccessCountdown.text(daysLeft: 1), "Access expires tomorrow")
        XCTAssertEqual(BankAccessCountdown.text(daysLeft: 12), "Access expires in 12 days")
    }

    // MARK: Scheduling

    func testEachConnectedBankGetsItsOwnWarning() async {
        let scheduler = RecordingScheduler()
        let bank = StubBank([connection(), connection(id: "c2", name: "Starling", connectedAt: date(3, 10, 9))])
        let service = makeService(bank: bank, scheduler: scheduler)

        await service.update()

        XCTAssertEqual(scheduler.pending, [id("c1"): warningDate, id("c2"): date(6, 1, 10)])
        XCTAssertEqual(service.settings.scheduled, [id("c1"): warningDate, id("c2"): date(6, 1, 10)])
    }

    func testNothingIsScheduledTwice() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()
        // The next launch.
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()

        XCTAssertEqual(scheduler.scheduleCalls, 1)
    }

    func testDisconnectingABankRemovesItsWarning() async {
        let scheduler = RecordingScheduler()
        let bank = StubBank([connection(), connection(id: "c2", name: "Starling")])
        let service = makeService(bank: bank, scheduler: scheduler)
        await service.update()

        bank.connected = [connection()]
        await service.update()

        XCTAssertEqual(Set(scheduler.pending.keys), [id("c1")])
        XCTAssertEqual(Set(service.settings.scheduled.keys), [id("c1")])
    }

    func testReconnectingMovesTheWarningToTheNewNinetyDays() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()

        // Reconnected on 10 May: a new connection replaces the old one, and runs until 8 August.
        bank.connected = [connection(id: "c9", connectedAt: date(5, 10, 8))]
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 10, 8)).update()

        XCTAssertEqual(scheduler.pending, [id("c9"): date(8, 1, 10)])
        XCTAssertEqual(scheduler.cancelled, [id("c1")])
    }

    func testABankThatNeedsReconnectingLosesItsWarning() async {
        let scheduler = RecordingScheduler()
        let bank = StubBank([connection()])
        let service = makeService(bank: bank, scheduler: scheduler)
        await service.update()

        bank.connected = [connection(needsReconnect: true)]
        await service.update()

        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testAWarningWhoseTimeHasPassedIsRemovedInCaseQuietHoursHoldIt() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()

        let later = makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 24))
        await later.update()

        XCTAssertEqual(scheduler.cancelled, [id()])
        XCTAssertTrue(later.settings.scheduled.isEmpty)
        XCTAssertEqual(scheduler.scheduleCalls, 1)
    }

    // MARK: TrueLayer's real end date, and warnings that are already due

    func testTheRealEndDateReplacesTheEstimate() throws {
        // TrueLayer says access ends on 10 May, sooner than the 90-day estimate (30 May).
        let real = BankConnection(id: "c1", providerName: "Monzo", providerID: "c1", connectedAt: connectedAt,
                                  consentExpiresAt: date(5, 10, 9))
        let plan = try XCTUnwrap(BankExpiryReminderPlan.make(for: real, now: connectedAt, calendar: calendar))
        XCTAssertEqual(plan.fireDate, date(5, 3, 10))
        XCTAssertEqual(BankAccessCountdown.daysLeft(for: real, now: date(5, 8), calendar: calendar), 2)
    }

    func testABankFoundWithUnderAWeekLeftIsWarnedStraightAwayOnce() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        // Three days before access runs out, and no warning was ever scheduled (the app just updated).
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 27)).update()
        XCTAssertEqual(scheduler.delivered.map(\.id), [id()])
        XCTAssertTrue(scheduler.delivered.first?.title.contains("Monzo") == true)
        XCTAssertEqual(scheduler.scheduleCalls, 0)

        // The next update the same day, or the day after, doesn't send it again.
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 27, 18)).update()
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 28)).update()
        XCTAssertEqual(scheduler.delivered.count, 1)
    }

    func testAWarningAlreadyScheduledForThatDateIsNotSentAgain() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 24)).update()
        XCTAssertTrue(scheduler.delivered.isEmpty, "It was scheduled for 23 May and has been shown")
    }

    func testAnEarlierRealEndDateSendsTheWarningNow() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults).update()
        // A sync on 5 May learns access really ends on 10 May: the scheduled warning (23 May) is
        // too late, so it's sent now.
        bank.connected = [BankConnection(id: "c1", providerName: "Monzo", providerID: "c1", connectedAt: connectedAt,
                                         consentExpiresAt: date(5, 10, 9))]
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 5)).update()
        XCTAssertEqual(scheduler.delivered.map(\.id), [id()])
        XCTAssertEqual(scheduler.cancelled, [id()], "The old warning for 23 May goes")
    }

    func testNoLateWarningWhenSwitchedOffOrAfterAccessHasGone() async {
        let scheduler = RecordingScheduler()
        let defaults = makeDefaults()
        let bank = StubBank([connection()])
        await makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(6, 2)).update()
        XCTAssertTrue(scheduler.delivered.isEmpty)
        let off = makeService(bank: bank, scheduler: scheduler, defaults: makeDefaults(), now: date(5, 27))
        await off.setEnabled(false)
        await off.update()
        XCTAssertTrue(scheduler.delivered.isEmpty)
    }

    // MARK: The switch and permission

    func testWarningIsOnUntilSwitchedOff() async {
        let scheduler = RecordingScheduler()
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)
        let on = await service.isOn()
        XCTAssertTrue(on)

        await service.update()
        let result = await service.setEnabled(false)

        XCTAssertFalse(result)
        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertTrue(service.settings.scheduled.isEmpty)
        let off = await service.isOn()
        XCTAssertFalse(off)

        await service.update()
        XCTAssertTrue(scheduler.pending.isEmpty, "Stays off after the next bank sync")
    }

    func testSwitchingBackOnSchedulesStraightAway() async {
        let scheduler = RecordingScheduler()
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)
        await service.setEnabled(false)

        let result = await service.setEnabled(true)

        XCTAssertTrue(result)
        XCTAssertEqual(scheduler.pending, [id(): warningDate])
    }

    func testTheSwitchIsKeptBetweenLaunches() async {
        let defaults = makeDefaults()
        await makeService(bank: StubBank([connection()]), scheduler: RecordingScheduler(), defaults: defaults).setEnabled(false)

        let scheduler = RecordingScheduler()
        await makeService(bank: StubBank([connection()]), scheduler: scheduler, defaults: defaults).update()

        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertEqual(defaults.object(forKey: BankExpiryReminderSettings.enabledKey) as? Bool, false)
    }

    func testAnUpdateNeverBringsUpThePermissionPrompt() async {
        let scheduler = RecordingScheduler()
        scheduler.undecided = true
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)

        await service.update()

        XCTAssertEqual(scheduler.authorizationRequests, 0)
        XCTAssertTrue(scheduler.pending.isEmpty)
        let on = await service.isOn()
        XCTAssertFalse(on, "The switch shows off until notifications are allowed")
    }

    func testTurningTheSwitchOnAsksForPermission() async {
        let scheduler = RecordingScheduler()
        scheduler.undecided = true
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)

        let result = await service.setEnabled(true)

        XCTAssertTrue(result)
        XCTAssertGreaterThanOrEqual(scheduler.authorizationRequests, 1)
        XCTAssertFalse(scheduler.undecided)
        XCTAssertEqual(scheduler.pending, [id(): warningDate])
    }

    func testTheSwitchGoesBackOffWhenPermissionIsRefused() async {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)

        let result = await service.setEnabled(true)

        XCTAssertFalse(result)
        XCTAssertFalse(service.settings.isEnabled)
        XCTAssertTrue(scheduler.pending.isEmpty)
    }

    func testTheSwitchShowsOffWhileNotificationsAreRefused() async {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)

        let on = await service.isOn()

        XCTAssertFalse(on)
        XCTAssertTrue(service.settings.isEnabled, "The choice is kept for when notifications are allowed again")
    }

    func testErasingRemovesEveryWarning() async {
        let scheduler = RecordingScheduler()
        let service = makeService(bank: StubBank([connection(), connection(id: "c2", name: "Starling")]), scheduler: scheduler)
        await service.update()

        service.cancelAll()

        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertTrue(service.settings.scheduled.isEmpty)
    }

    func testNothingIsScheduledWhileNotificationsAreRefused() async {
        let scheduler = RecordingScheduler()
        scheduler.grantsAuthorization = false
        let service = makeService(bank: StubBank([connection()]), scheduler: scheduler)

        await service.update()

        XCTAssertTrue(scheduler.pending.isEmpty)
        XCTAssertTrue(service.settings.scheduled.isEmpty)
    }

    // MARK: The notification rules

    func testWarningWaitsForQuietHoursButTakesNoPlaceUnderTheCap() async {
        XCTAssertEqual(NotificationPolicy.kind(ofNotificationID: id()), .reminder)

        let defaults = makeDefaults()
        let preferences = NotificationPreferences(defaults: defaults)
        preferences.quietHoursEnabled = true
        preferences.quietHoursStartMinutes = 22 * 60
        preferences.quietHoursEndMinutes = 11 * 60
        preferences.weeklyAlertCap = 3
        let base = RecordingScheduler()
        let policy = PolicyNotificationScheduler(base: base, preferences: preferences, calendar: calendar, now: { [connectedAt] in connectedAt })
        let service = BankExpiryReminderService(bank: StubBank([connection()]), defaults: defaults, scheduler: policy,
                                                calendar: calendar, now: { [connectedAt] in connectedAt })

        await service.update()

        XCTAssertEqual(base.pending, [id(): date(5, 23, 11)])
        XCTAssertTrue(preferences.alertLog.isEmpty)
    }

    // MARK: The bank list

    func testTheBankListShowsTheCountdownAndTheSwitch() async {
        let scheduler = RecordingScheduler()
        let bank = StubBank([connection()])
        let defaults = makeDefaults()
        let service = makeService(bank: bank, scheduler: scheduler, defaults: defaults, now: date(5, 25, 15))
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let sync = TransactionSyncService(bank: bank, repository: TransactionRepository(container: container), defaults: defaults)
        let model = BankConnectionViewModel(bank: bank, sync: sync, expiryReminder: service, now: { [self] in date(5, 25, 15) })

        await model.refreshExpiryWarning()
        XCTAssertTrue(model.canWarnBeforeExpiry)
        XCTAssertTrue(model.warnsBeforeExpiry)
        XCTAssertEqual(model.daysLeft(for: connection()), 5)

        await model.setWarnsBeforeExpiry(false)
        XCTAssertFalse(model.warnsBeforeExpiry)
        XCTAssertFalse(service.settings.isEnabled)
    }

    // MARK: Doubles

    private final class StubBank: BankService, @unchecked Sendable {
        var connected: [BankConnection]

        init(_ connected: [BankConnection]) { self.connected = connected }

        var isConfigured: Bool { true }
        func connections() -> [BankConnection] { connected }
        func makeAuthorizationRequest() throws -> BankAuthorizationRequest { throw BankError.notConfigured }
        func completeAuthorization(callbackURL: URL, request: BankAuthorizationRequest) async throws -> BankConnection {
            throw BankError.notConfigured
        }
        func fetchTransactions(since: Date, until: Date) async -> BankFetchResult { BankFetchResult() }
        func disconnect(connectionID: String) async { connected.removeAll { $0.id == connectionID } }
        func disconnectAll() async { connected = [] }
    }

    private final class RecordingScheduler: NotificationScheduling {
        var grantsAuthorization = true
        var undecided = false
        var authorizationRequests = 0
        var scheduleCalls = 0
        /// What the system would still deliver: identifier to when.
        var pending: [String: Date] = [:]
        var cancelled: [String] = []

        func requestAuthorization() async -> Bool {
            authorizationRequests += 1
            if grantsAuthorization { undecided = false }
            return grantsAuthorization
        }

        func permissionIsUndecided() async -> Bool { undecided }

        func schedule(id: String, title: String, body: String, at date: Date) async {
            scheduleCalls += 1
            pending[id] = date
        }

        /// Sent straight away: identifier and title.
        var delivered: [(id: String, title: String)] = []

        func deliver(id: String, title: String, body: String) async {
            delivered.append((id, title))
        }

        func cancel(id: String) {
            cancelled.append(id)
            pending[id] = nil
        }
    }
}
