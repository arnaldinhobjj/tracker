import SharedModels
import SwiftUI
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
        func deliver(id: String, title: String, body: String) async {}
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

    func testTheSummaryNamesTodaysBiggestPurchase() throws {
        let morning = date(3, 9)
        var withBiggest = snapshot(at: morning)
        withBiggest.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: nil, typicalDayMinor: nil,
                                                           biggestTodayMerchant: "Currys", biggestTodayMinor: 600)
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withBiggest, now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("Biggest: Currys (£6.00)."), plan.body)
        withBiggest.transactionCount = 1
        XCTAssertNil(DailySummaryPlan.biggestToday(snapshot: withBiggest, now: morning, calendar: calendar), "One purchase is its own biggest")
        withBiggest.transactionCount = 2
        XCTAssertNil(DailySummaryPlan.biggestToday(snapshot: withBiggest, now: date(4, 9), calendar: calendar), "Worked out yesterday")
    }

    func testTheSummaryGivesYesterdaysTotal() throws {
        let morning = date(3, 9)
        var withYesterday = snapshot(at: morning)
        withYesterday.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: 1_400,
                                                             typicalDayMinor: nil)
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withYesterday, now: morning, minutesAfterMidnight: 20 * 60,
                                                       calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("Yesterday: £14.00."), plan.body)
        XCTAssertTrue(plan.body.contains("£1.50 less than yesterday."), plan.body)
        XCTAssertNil(DailySummaryPlan.yesterdayTotal(snapshot: withYesterday, now: date(4, 9), calendar: calendar), "Worked out yesterday")
        withYesterday.recentDays?.yesterdayMinor = nil
        XCTAssertNil(DailySummaryPlan.yesterdayTotal(snapshot: withYesterday, now: morning, calendar: calendar), "History starts today")
    }

    func testTheSummaryComparesWithYesterday() throws {
        let morning = date(3, 9)
        var withYesterday = snapshot(at: morning)
        withYesterday.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: 850,
                                                             typicalDayMinor: nil)
        XCTAssertEqual(DailySummaryPlan.againstYesterday(snapshot: withYesterday, now: morning, calendar: calendar),
                       "£4.00 more than yesterday.", "£12.50 today")
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withYesterday, now: morning, minutesAfterMidnight: 20 * 60,
                                                       calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("£4.00 more than yesterday. Yesterday: £8.50."), plan.body)
        withYesterday.recentDays?.yesterdayMinor = 1_200
        XCTAssertNil(DailySummaryPlan.againstYesterday(snapshot: withYesterday, now: morning, calendar: calendar), "Within £1")
        withYesterday.recentDays?.yesterdayMinor = 0
        XCTAssertNil(DailySummaryPlan.againstYesterday(snapshot: withYesterday, now: morning, calendar: calendar), "Nothing yesterday")
    }

    func testTheSummaryGivesTheMonthSoFar() throws {
        let morning = date(3, 9)
        var withMonth = snapshot(at: morning)
        withMonth.monthTotal = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(1, 0)), spentMinor: 42_000)
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withMonth, now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("£420.00 so far this month. Today was 3% of the month so far. About £140.00 a day this month."),
                      plan.body)
        XCTAssertEqual(DailySummaryPlan.perDayThisMonth(snapshot: withMonth, now: morning, calendar: calendar),
                       "About £140.00 a day this month.", "£420 over 1–3 July")
        XCTAssertNil(DailySummaryPlan.perDayThisMonth(snapshot: withMonth, now: date(1, 9), calendar: calendar), "The month's first day")
        XCTAssertNil(DailySummaryPlan.shareOfMonth(snapshot: withMonth, now: date(1, 9), calendar: calendar), "The month's first day")
        withMonth.monthTotal?.spentMinor = 1_250
        XCTAssertNil(DailySummaryPlan.shareOfMonth(snapshot: withMonth, now: morning, calendar: calendar), "All of it was today")
        withMonth.monthTotal?.spentMinor = 42_000
        XCTAssertNil(DailySummaryPlan.monthSoFar(snapshot: withMonth, now: date(1, 9), calendar: calendar), "The month's first day")
        withMonth.monthTotal?.month = calendar.date(byAdding: .month, value: -1, to: calendar.startOfDay(for: date(1, 0)))!
        XCTAssertNil(DailySummaryPlan.monthSoFar(snapshot: withMonth, now: morning, calendar: calendar), "Last month's total")
    }

    func testTheSummarySaysWhatsDueTomorrow() throws {
        let morning = date(3, 9)
        var withUpcoming = snapshot(at: morning)
        withUpcoming.upcoming = [WidgetSnapshot.UpcomingPayment(merchant: "Netflix", amountMinor: 1_099, date: date(4, 0)),
                                 WidgetSnapshot.UpcomingPayment(merchant: "Gym", amountMinor: 3_000, date: date(6, 0))]
        XCTAssertEqual(DailySummaryPlan.dueTomorrow(snapshot: withUpcoming, now: morning, calendar: calendar),
                       "Netflix (£10.99) is due tomorrow.")
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withUpcoming, now: morning, minutesAfterMidnight: 20 * 60,
                                                       calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("Netflix (£10.99) is due tomorrow."), plan.body)
        withUpcoming.upcoming?.append(WidgetSnapshot.UpcomingPayment(merchant: "Phone", amountMinor: 1_501, date: date(4, 0)))
        XCTAssertEqual(DailySummaryPlan.dueTomorrow(snapshot: withUpcoming, now: morning, calendar: calendar),
                       "2 regular payments (£26.00) are due tomorrow.")
        XCTAssertNil(DailySummaryPlan.dueTomorrow(snapshot: withUpcoming, now: date(4, 9), calendar: calendar), "Yesterday's snapshot")
        withUpcoming.upcoming = nil
        XCTAssertNil(DailySummaryPlan.dueTomorrow(snapshot: withUpcoming, now: morning, calendar: calendar))
    }

    func testTheSummaryGivesTheWeekSoFar() throws {
        let morning = date(3, 9)
        var withWeek = snapshot(at: morning)
        withWeek.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: nil, typicalDayMinor: nil,
                                                        thisWeekMinor: 8_500)
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withWeek, now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("£85.00 so far this week."), plan.body)
        XCTAssertNil(DailySummaryPlan.weekSoFar(snapshot: withWeek, now: date(4, 9), calendar: calendar), "Worked out yesterday")
        withWeek.recentDays?.thisWeekMinor = nil
        XCTAssertNil(DailySummaryPlan.weekSoFar(snapshot: withWeek, now: morning, calendar: calendar), "The week's first day")
    }

    func testTheSummaryGivesWhatsLeftInBudgetsPerDay() throws {
        let morning = date(21, 9)
        var withBudgets = snapshot(at: morning)
        withBudgets.budgets = WidgetSnapshot.Budgets(month: date(1, 12), statuses: [
            BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 10_000),
            BudgetStatus(category: .eatingOut, limitMinor: 5_000, spentMinor: 5_000),
        ])
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withBudgets, now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("£10.00 a day left in your budgets for the rest of the month."),
                      "£100 over the ten days from tomorrow: \(plan.body)")
        XCTAssertNil(DailySummaryPlan.budgetsLeftPerDay(snapshot: withBudgets, now: date(31, 9), calendar: calendar), "The month's last day")
        XCTAssertNil(DailySummaryPlan.budgetsLeftPerDay(snapshot: snapshot(at: morning), now: morning, calendar: calendar), "No budgets")
        withBudgets.budgets?.month = calendar.date(byAdding: .month, value: -1, to: date(1, 12))!
        XCTAssertNil(DailySummaryPlan.budgetsLeftPerDay(snapshot: withBudgets, now: morning, calendar: calendar), "Last month's budgets")
    }

    func testTheSummaryComparesTodayWithATypicalDay() throws {
        let morning = date(3, 9)
        var withDays = snapshot(at: morning)
        withDays.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: nil, typicalDayMinor: 2_000)
        let plan = try XCTUnwrap(DailySummaryPlan.make(snapshot: withDays, now: morning, minutesAfterMidnight: 20 * 60, calendar: calendar))
        XCTAssertTrue(plan.body.hasSuffix("£7.50 less than a typical day."), plan.body)

        withDays.recentDays?.typicalDayMinor = 1_200
        XCTAssertEqual(DailySummaryPlan.typicalDayComparison(snapshot: withDays, now: morning, calendar: calendar), "About a typical day.")
        withDays.recentDays?.typicalDayMinor = 500
        XCTAssertEqual(DailySummaryPlan.typicalDayComparison(snapshot: withDays, now: morning, calendar: calendar),
                       "£7.50 more than a typical day.")
        withDays.recentDays?.day = calendar.startOfDay(for: date(2, 9))
        XCTAssertNil(DailySummaryPlan.typicalDayComparison(snapshot: withDays, now: morning, calendar: calendar), "Worked out yesterday")
    }

    func testSiriSpentYesterday() {
        let morning = date(3, 9)
        var withDays = snapshot(at: morning)
        withDays.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: morning), yesterdayMinor: 2_345, typicalDayMinor: nil)
        let answer = YesterdaySpendingAnswer(snapshot: withDays, now: morning, calendar: calendar)
        XCTAssertEqual(answer.totalMinor, 2_345)
        XCTAssertEqual(answer.text, "You spent £23.45 yesterday.")

        withDays.recentDays?.yesterdayMinor = 0
        XCTAssertEqual(YesterdaySpendingAnswer(snapshot: withDays, now: morning, calendar: calendar).text, "You didn't spend anything yesterday.")
        withDays.recentDays?.yesterdayMinor = nil
        XCTAssertTrue(YesterdaySpendingAnswer(snapshot: withDays, now: morning, calendar: calendar).text.contains("doesn't have"))
        XCTAssertTrue(YesterdaySpendingAnswer(snapshot: snapshot(at: morning), now: morning, calendar: calendar).text.contains("up to date"),
                      "An earlier version's snapshot")
        XCTAssertTrue(YesterdaySpendingAnswer(snapshot: withDays, now: date(4, 9), calendar: calendar).text.contains("up to date"),
                      "Written the day before")
        XCTAssertTrue(YesterdaySpendingAnswer(snapshot: nil, now: morning, calendar: calendar).text.contains("Connect a bank"))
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

@MainActor
final class BudgetAlertServiceTests: XCTestCase {
    private final class RecordingScheduler: NotificationScheduling {
        var allowed = true
        var delivered: [(id: String, title: String, body: String)] = []

        func requestAuthorization() async -> Bool { allowed }
        func schedule(id: String, title: String, body: String, at date: Date) async {}
        func deliver(id: String, title: String, body: String) async { delivered.append((id, title, body)) }
        func cancel(id: String) {}
    }

    private func tx(_ id: String, _ pence: Int, _ category: SpendCategory) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: Date(), hasTime: true, isPending: false)
    }

    func testAlertsAreSentOnceAndOnlyWhenOn() async throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        settings.categoryBudgets = [.eatingOut: 10_000, .groceries: 20_000]
        let scheduler = RecordingScheduler()
        let service = BudgetAlertService(settings: settings, repository: repository, scheduler: scheduler)
        try repository.apply([tx("1", 8_500, .eatingOut), tx("2", 1_000, .groceries)], refreshedAccountIDs: [])

        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty, "Off by default")

        scheduler.allowed = false
        let refused = await service.setEnabled(true)
        XCTAssertFalse(refused)
        XCTAssertFalse(settings.budgetAlertsEnabled)

        scheduler.allowed = true
        let enabled = await service.setEnabled(true)
        XCTAssertTrue(enabled)
        XCTAssertEqual(scheduler.delivered.map(\.title), ["Nearly at your Eating out budget"])
        XCTAssertEqual(scheduler.delivered.first?.body, "£85.00 of £100.00 spent this month. £15.00 left.")

        await service.check()
        XCTAssertEqual(scheduler.delivered.count, 1, "Not repeated")

        try repository.apply([tx("3", 2_000, .eatingOut)], refreshedAccountIDs: [])
        await service.check()
        XCTAssertEqual(scheduler.delivered.last?.title, "Over your Eating out budget")

        // Left out of spending: a reimbursed dinner doesn't count towards the budget.
        try repository.setNote(nil, excludedFromSpending: true, forTransactionID: "3")
        settings.budgetAlertsSent = []
        await service.check()
        XCTAssertEqual(scheduler.delivered.last?.title, "Nearly at your Eating out budget")
    }
}

@MainActor
final class AppLockTests: XCTestCase {
    private final class FakeAuthenticator: DeviceAuthenticating {
        var available = true
        var succeeds = true
        var requests = 0

        func canAuthenticate() -> Bool { available }
        func authenticate(reason: String) async -> Bool {
            requests += 1
            return succeeds
        }
    }

    private func makeSettings() -> AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
    }

    func testTurningTheLockOnNeedsAPasscodeAndConfirmation() async {
        let settings = makeSettings()
        let authenticator = FakeAuthenticator()
        let lock = AppLock(settings: settings, authenticator: authenticator)
        XCTAssertFalse(lock.isLocked, "Off by default")

        authenticator.available = false
        let unavailable = await lock.setEnabled(true)
        XCTAssertEqual(unavailable, .unavailable)
        authenticator.available = true
        authenticator.succeeds = false
        let cancelled = await lock.setEnabled(true)
        XCTAssertEqual(cancelled, .notConfirmed)
        XCTAssertFalse(settings.appLockEnabled)

        authenticator.succeeds = true
        let enabled = await lock.setEnabled(true)
        XCTAssertEqual(enabled, .enabled)
        XCTAssertTrue(settings.appLockEnabled)
        XCTAssertFalse(lock.isLocked, "Not locked until the app goes to the background")
    }

    func testReportsEveryChangeSoTheLockWindowFollows() async {
        let settings = makeSettings()
        settings.appLockEnabled = true
        let lock = AppLock(settings: settings, authenticator: FakeAuthenticator())
        var changes = 0
        lock.onChange = { changes += 1 }

        lock.sceneDidChange(to: .background)
        XCTAssertGreaterThan(changes, 0, "Going to the background shows the lock window")
        let afterBackground = changes
        await lock.unlock()
        XCTAssertGreaterThan(changes, afterBackground, "Unlocking hides it")
        XCTAssertFalse(lock.isLocked || lock.isCovered)
    }

    func testNotificationsShowWhileTheAppIsOpen() {
        XCTAssertTrue(ForegroundNotificationPresenter.foregroundOptions.contains(.banner),
                      "A budget alert sent while DayLedger is open is shown, not silently used up")
        XCTAssertTrue(ForegroundNotificationPresenter.foregroundOptions.contains(.list))
    }

    func testLocksInTheBackgroundAndHidesInTheAppSwitcher() async {
        let settings = makeSettings()
        settings.appLockEnabled = true
        let authenticator = FakeAuthenticator()
        let lock = AppLock(settings: settings, authenticator: authenticator)
        XCTAssertTrue(lock.isLocked, "Locked at launch")

        authenticator.succeeds = false
        await lock.unlock()
        XCTAssertTrue(lock.isLocked)
        authenticator.succeeds = true
        await lock.unlock()
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(lock.isCovered)

        lock.sceneDidChange(to: .inactive)
        XCTAssertTrue(lock.isCovered, "Hidden in the app switcher")
        XCTAssertFalse(lock.isLocked)
        lock.sceneDidChange(to: .active)
        XCTAssertFalse(lock.isCovered)

        lock.sceneDidChange(to: .background)
        XCTAssertTrue(lock.isLocked)
    }

    func testTurningTheLockOffUnlocks() async {
        let settings = makeSettings()
        settings.appLockEnabled = true
        let lock = AppLock(settings: settings, authenticator: FakeAuthenticator())
        let result = await lock.setEnabled(false)
        XCTAssertEqual(result, .disabled)
        XCTAssertFalse(lock.isLocked)
        XCTAssertFalse(settings.appLockEnabled)
    }
}

@MainActor
final class WeeklySummaryTests: XCTestCase {
    private final class FakeScheduler: NotificationScheduling {
        var allowed = true
        var scheduled: [(id: String, body: String, date: Date)] = []
        var cancelled = 0

        func requestAuthorization() async -> Bool { allowed }
        func schedule(id: String, title: String, body: String, at date: Date) async { scheduled.append((id, body, date)) }
        func deliver(id: String, title: String, body: String) async {}
        func cancel(id: String) { cancelled += 1 }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    /// July 2024: Monday the 1st to Sunday the 7th.
    private func date(_ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func spend(_ id: String, _ pence: Int, _ category: SpendCategory, _ date: Date) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: id, rawDescription: id, amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: date, hasTime: true, isPending: false)
    }

    func testTheWeeksFiguresOnTheDayBeforeAndAGeneralLineBefore() throws {
        let all = [
            spend("last week", 4_000, .eatingOut, date(6, 28, 12)),
            spend("too early", 9_900, .shopping, date(6, 23, 12)),
            spend("tesco", 3_000, .groceries, date(7, 1, 12)),
            spend("pret", 500, .coffee, date(7, 6, 9)),
        ]
        let lookup: (Date, Date) -> [BankTransaction] = { start, end in all.filter { $0.timestamp >= start && $0.timestamp < end } }

        let saturday = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, now: date(7, 6, 20),
                                                            calendar: calendar))
        XCTAssertEqual(saturday.fireDate, date(7, 7, 18), "Sunday at 6pm")
        XCTAssertTrue(saturday.body.contains("£35.00"), saturday.body)
        XCTAssertTrue(saturday.body.contains("£5.00 less than last week"), saturday.body)
        XCTAssertTrue(saturday.body.contains("Groceries (£30.00)"), saturday.body)

        let wednesday = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, now: date(7, 3, 12),
                                                             calendar: calendar))
        XCTAssertEqual(wednesday.fireDate, date(7, 7, 18))
        XCTAssertFalse(wednesday.body.contains("£"), "The week isn't over yet")

        let sundayEvening = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, now: date(7, 7, 19),
                                                                 calendar: calendar))
        XCTAssertEqual(sundayEvening.fireDate, date(7, 14, 18), "Already shown: next Sunday")

        XCTAssertNil(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: false, now: date(7, 6, 20), calendar: calendar))

        // Monday 1 July had spending; Tuesday to Friday didn't (Saturday isn't over yet).
        let withDays = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(6, 23, 12),
                                                            now: date(7, 6, 20), calendar: calendar))
        XCTAssertTrue(withDays.body.hasSuffix("4 no-spend days."), withDays.body)
        let startedWednesday = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(7, 3, 9),
                                                                    now: date(7, 6, 20), calendar: calendar))
        XCTAssertTrue(startedWednesday.body.hasSuffix("3 no-spend days."), startedWednesday.body)
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [], lastWeek: [], noSpendDays: 1).hasSuffix("1 no-spend day."))
        XCTAssertTrue(withDays.body.contains("Biggest: tesco (£30.00)."), withDays.body)
    }

    func testTheWeeksMostExpensiveDay() {
        let monday = date(7, 1, 12)
        let saturday = date(7, 6, 12)
        let daily = [DailySpend(day: calendar.startOfDay(for: monday), amountMinor: 1_000),
                     DailySpend(day: calendar.startOfDay(for: date(7, 2, 12)), amountMinor: 0),
                     DailySpend(day: calendar.startOfDay(for: saturday), amountMinor: 3_000)]
        let body = WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday), spend("b", 3_000, .shopping, saturday)],
                                          lastWeek: [], daily: daily, calendar: calendar)
        XCTAssertTrue(body.contains("Most expensive day: "), body)
        XCTAssertTrue(body.contains("(£30.00)."), body)
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday)], lastWeek: [],
                                              daily: Array(daily.prefix(2)), calendar: calendar).contains("Most expensive day"),
                       "Only one day with spending")
    }

    func testComparisons() {
        let monday = date(7, 1, 12)
        XCTAssertEqual(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday)], lastWeek: []),
                       "You spent £10.00 this week. Most on \(SpendCategory.coffee.displayName) (£10.00). About £1.43 a day. 1 purchase.")
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_500, .coffee, monday)],
                                             lastWeek: [spend("b", 1_000, .coffee, monday)]).contains("£5.00 more than last week"))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday)],
                                             lastWeek: [spend("b", 1_000, .coffee, monday)]).contains("the same as last week"))
        XCTAssertEqual(WeeklySummaryPlan.body(thisWeek: [], lastWeek: [spend("b", 1_000, .coffee, monday)]),
                       "You spent £0.00 this week, £10.00 less than last week.")
    }

    func testPurchasesAndTheCategoryUpOnLastWeek() {
        let monday = date(7, 1, 12)
        let body = WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday), spend("b", 4_000, .shopping, monday),
                                                     spend("c", 500, .coffee, monday)],
                                          lastWeek: [spend("d", 1_500, .shopping, monday), spend("e", 1_400, .coffee, monday)])
        XCTAssertTrue(body.contains(" 3 purchases. Average purchase: £18.33."), body)
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday)], lastWeek: []).contains("Average purchase"),
                       "Not for one purchase")
        XCTAssertTrue(body.contains("\(SpendCategory.shopping.displayName) up £25.00 on last week."), body)
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday)], lastWeek: [spend("b", 950, .coffee, monday)])
            .contains("on last week."), "Under £1")
    }

    func testAboutADay() {
        let monday = date(7, 1, 12)
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [spend("a", 7_000, .coffee, monday)], lastWeek: []).contains("About £10.00 a day."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [], lastWeek: []).contains("a day."), "Nothing spent")
    }

    func testRefundsThisWeek() {
        let monday = date(7, 1, 12)
        var refund = spend("r", 800, .shopping, monday)
        refund.direction = .credit
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [spend("a", 3_000, .shopping, monday), refund], lastWeek: [])
            .contains("£8.00 back in refunds."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("a", 3_000, .shopping, monday)], lastWeek: []).contains("refunds"))
    }

    func testMerchantPaidMostOftenThisWeek() {
        let monday = date(7, 1, 12)
        var first = spend("p1", 400, .coffee, monday)
        first.merchant = "Pret"
        var second = spend("p2", 450, .coffee, date(7, 2, 12))
        second.merchant = "Pret"
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [first, second, spend("a", 3_000, .shopping, monday)], lastWeek: [])
            .contains("Most often: Pret (2 times)."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [first, spend("a", 3_000, .shopping, monday)], lastWeek: []).contains("Most often"))
    }

    func testTheWeeksBusiestDay() {
        let tuesday = date(7, 2, 12)
        let busy = [spend("a", 300, .coffee, tuesday), spend("b", 500, .coffee, tuesday), spend("c", 900, .eatingOut, tuesday)]
        let monday = spend("d", 3_000, .shopping, date(7, 1, 12))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: busy + [monday], lastWeek: [], calendar: calendar)
            .contains("Busiest day: Tuesday (3 purchases)."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: busy, lastWeek: [], calendar: calendar).contains("Busiest day"),
                       "All on one day")
    }

    func testCashTakenOutThisWeek() {
        let monday = date(7, 1, 12)
        let cash = spend("atm", 4_000, .cash, date(7, 2, 12))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [cash, spend("a", 3_000, .shopping, monday)], lastWeek: [])
            .contains("£40.00 taken out in cash."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("a", 3_000, .shopping, monday)], lastWeek: []).contains("in cash"))
    }

    func testNewMerchantsThisWeek() throws {
        let monday = date(7, 1, 12)
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [spend("a", 3_000, .shopping, monday)], lastWeek: [], newMerchants: 2)
            .hasSuffix("2 new merchants."))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: [], lastWeek: [], newMerchants: 1).hasSuffix("1 new merchant."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [], lastWeek: []).contains("new merchant"))

        var tesco = spend("t1", 2_000, .groceries, date(6, 10, 12))
        tesco.merchant = "Tesco"
        var tescoAgain = spend("t2", 3_000, .groceries, monday)
        tescoAgain.merchant = "Tesco"
        var ikea = spend("i", 5_000, .home, monday)
        ikea.merchant = "Ikea"
        let all = [tesco, tescoAgain, ikea]
        let lookup: (Date, Date) -> [BankTransaction] = { start, end in all.filter { $0.timestamp >= start && $0.timestamp < end } }
        let plan = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(6, 1, 12),
                                                        now: date(7, 6, 20), calendar: calendar))
        XCTAssertTrue(plan.body.contains("1 new merchant."), plan.body)
        let short = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(6, 26, 12),
                                                         now: date(7, 6, 20), calendar: calendar))
        XCTAssertFalse(short.body.contains("new merchant"), "History doesn't go back before last week")
    }

    func testWeekendSpending() {
        let monday = date(7, 1, 12)
        let saturday = date(7, 6, 12)
        let body = WeeklySummaryPlan.body(thisWeek: [spend("a", 1_000, .coffee, monday), spend("b", 3_000, .shopping, saturday)],
                                          lastWeek: [], calendar: calendar)
        XCTAssertTrue(body.contains("£30.00 at the weekend."), body)
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: [spend("b", 3_000, .shopping, saturday)], lastWeek: [], calendar: calendar)
            .contains("at the weekend"), "All of it was at the weekend")
    }

    func testAgainstTheWeeklyAverage() throws {
        let monday = date(7, 1, 12)
        let week = [spend("a", 6_000, .coffee, monday)]
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: week, lastWeek: [], averageWeekMinor: 5_000)
            .contains("£10.00 above your weekly average."))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: week, lastWeek: [], averageWeekMinor: 8_000)
            .contains("£20.00 below your weekly average."))
        XCTAssertTrue(WeeklySummaryPlan.body(thisWeek: week, lastWeek: [], averageWeekMinor: 6_050)
            .contains("About your weekly average."))
        XCTAssertFalse(WeeklySummaryPlan.body(thisWeek: week, lastWeek: [], averageWeekMinor: nil).contains("average"))

        // £200 over the four weeks from Monday 3 June: £50 a week.
        let all = week + [spend("b", 20_000, .shopping, date(6, 3, 12))]
        let lookup: (Date, Date) -> [BankTransaction] = { start, end in all.filter { $0.timestamp >= start && $0.timestamp < end } }
        let covered = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(6, 1, 12),
                                                           now: date(7, 6, 20), calendar: calendar))
        XCTAssertTrue(covered.body.contains("£10.00 above your weekly average."), covered.body)
        let short = try XCTUnwrap(WeeklySummaryPlan.make(transactions: lookup, hasTransactions: true, firstDay: date(6, 4, 12),
                                                         now: date(7, 6, 20), calendar: calendar))
        XCTAssertFalse(short.body.contains("weekly average"), "History starts after the four weeks do")
    }

    func testOnlyWhenOnAndAllowed() async throws {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let scheduler = FakeScheduler()
        let service = WeeklySummaryService(settings: settings, repository: repository, scheduler: scheduler, calendar: calendar)

        let enabled = await service.setEnabled(true)
        XCTAssertTrue(enabled)
        XCTAssertTrue(scheduler.scheduled.isEmpty, "No transactions yet")

        try repository.apply([spend("tesco", 3_000, .groceries, Date())], refreshedAccountIDs: [])
        await service.update()
        XCTAssertEqual(scheduler.scheduled.map(\.id), [WeeklySummaryService.notificationID])
        await service.update()
        XCTAssertEqual(scheduler.scheduled.count, 1, "Nothing changed: not rescheduled")

        await service.setEnabled(false)
        XCTAssertFalse(settings.weeklySummaryEnabled)
        XCTAssertGreaterThan(scheduler.cancelled, 0)

        scheduler.allowed = false
        let refused = await service.setEnabled(true)
        XCTAssertFalse(refused)
        XCTAssertFalse(settings.weeklySummaryEnabled, "Stays off without permission")

        settings.weeklySummaryEnabled = true
        settings.resetToDefaults()
        XCTAssertFalse(settings.weeklySummaryEnabled)
    }
}

@MainActor
final class LargePaymentAlertTests: XCTestCase {
    private final class RecordingScheduler: NotificationScheduling {
        var allowed = true
        var delivered: [(id: String, title: String, body: String)] = []

        func requestAuthorization() async -> Bool { allowed }
        func schedule(id: String, title: String, body: String, at date: Date) async {}
        func deliver(id: String, title: String, body: String) async { delivered.append((id, title, body)) }
        func cancel(id: String) {}
    }

    private func payment(_ id: String, _ merchant: String, _ pence: Int, hoursAgo: Double, pending: Bool = false,
                         direction: TransactionDirection = .debit, category: SpendCategory = .shopping) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence, direction: direction,
                        bankCategory: "PURCHASE", category: category, timestamp: Date().addingTimeInterval(-hoursAgo * 3_600),
                        hasTime: true, isPending: pending)
    }

    private func make() -> (LargePaymentAlertService, AppSettings, TransactionRepository, RecordingScheduler) {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let scheduler = RecordingScheduler()
        return (LargePaymentAlertService(settings: settings, repository: repository, scheduler: scheduler), settings, repository, scheduler)
    }

    func testEachNewLargePaymentOnceAndNotThoseAlreadyThere() async throws {
        let (service, settings, repository, scheduler) = make()
        XCTAssertFalse(settings.largePaymentAlertsEnabled, "Off by default")
        XCTAssertEqual(settings.largePaymentThresholdMinor, 10_000)
        try repository.apply([payment("old", "Currys", 40_000, hoursAgo: 5)], refreshedAccountIDs: [])

        let enabled = await service.setEnabled(true)
        XCTAssertTrue(enabled)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty, "Already in DayLedger when turned on")

        try repository.apply([
            payment("p1", "IKEA", 12_500, hoursAgo: 1, pending: true),
            payment("small", "Tesco", 9_999, hoursAgo: 1),
            payment("in", "Employer", 200_000, hoursAgo: 1, direction: .credit, category: .income),
            payment("move", "Savings", 50_000, hoursAgo: 1, category: .transfer),
        ], refreshedAccountIDs: [])
        await service.check()
        XCTAssertEqual(scheduler.delivered.map(\.body), ["£125.00 at IKEA."], "Spending only, at or over £100")

        // The pending payment settles with a new id: no second alert.
        try repository.apply([payment("s1", "IKEA", 12_500, hoursAgo: 1)], refreshedAccountIDs: [])
        await service.check()
        XCTAssertEqual(scheduler.delivered.count, 1)
    }

    func testRaisingOrLoweringTheAmountDoesntAlertForPaymentsAlreadyThere() async throws {
        let (service, settings, repository, scheduler) = make()
        await service.setEnabled(true)
        try repository.apply([payment("1", "Boots", 6_000, hoursAgo: 2)], refreshedAccountIDs: [])
        service.setThreshold(5_000)
        await service.check()
        XCTAssertTrue(scheduler.delivered.isEmpty)
        XCTAssertEqual(settings.largePaymentThresholdMinor, 5_000)

        try repository.apply([payment("2", "Argos", 5_000, hoursAgo: 1)], refreshedAccountIDs: [])
        await service.check()
        XCTAssertEqual(scheduler.delivered.count, 1, "Exactly the amount counts")
    }

    func testStaysOffWithoutPermissionAndResets() async {
        let (service, settings, _, scheduler) = make()
        scheduler.allowed = false
        let enabled = await service.setEnabled(true)
        XCTAssertFalse(enabled)
        XCTAssertFalse(settings.largePaymentAlertsEnabled)

        settings.largePaymentAlertsEnabled = true
        settings.largePaymentThresholdMinor = 25_000
        settings.largePaymentAlertsSent = ["x"]
        settings.resetToDefaults()
        XCTAssertFalse(settings.largePaymentAlertsEnabled)
        XCTAssertEqual(settings.largePaymentThresholdMinor, 10_000)
        XCTAssertTrue(settings.largePaymentAlertsSent.isEmpty)
    }
}

final class BudgetLeftAnswerTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))!
    }

    private func snapshot(_ statuses: [BudgetStatus], month: Int = 3, connected: Bool = true) -> WidgetSnapshot {
        WidgetSnapshot(day: calendar.startOfDay(for: date(3, 10)), generatedAt: date(3, 10), totalSpentMinor: 0, transactionCount: 0,
                       latest: [], hasBankConnection: connected, needsReconnect: false,
                       budgets: WidgetSnapshot.Budgets(month: date(month, 1), statuses: statuses))
    }

    func testAllBudgetsTogetherAndOneCategory() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 12_550),
                        BudgetStatus(category: .eatingOut, limitMinor: 5_000, spentMinor: 6_000)]
        let now = date(3, 20)

        let all = BudgetLeftAnswer(snapshot: snapshot(statuses), category: nil, now: now, calendar: calendar)
        XCTAssertEqual(all.remainingMinor, 6_450)
        XCTAssertEqual(all.text, "You have £64.50 left of your £250.00 budgets this month. One category is over its budget.")

        let groceries = BudgetLeftAnswer(snapshot: snapshot(statuses), category: .groceries, now: now, calendar: calendar)
        XCTAssertEqual(groceries.remainingMinor, 7_450)
        XCTAssertEqual(groceries.text, "You have £74.50 left of your £200.00 Groceries budget this month.")

        let eatingOut = BudgetLeftAnswer(snapshot: snapshot(statuses), category: .eatingOut, now: now, calendar: calendar)
        XCTAssertEqual(eatingOut.remainingMinor, -1_000)
        XCTAssertEqual(eatingOut.text, "You're £10.00 over your £50.00 Eating out budget this month.")

        let coffee = BudgetLeftAnswer(snapshot: snapshot(statuses), category: .coffee, now: now, calendar: calendar)
        XCTAssertEqual(coffee.text, "You haven't set a budget for Coffee.")
    }

    func testNothingToAnswerFrom() {
        let now = date(3, 20)
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 30_000)]
        XCTAssertEqual(BudgetLeftAnswer(snapshot: snapshot(statuses), category: nil, now: now, calendar: calendar).text,
                       "You're £100.00 over your £200.00 budgets this month.")
        XCTAssertTrue(BudgetLeftAnswer(snapshot: nil, category: nil, now: now, calendar: calendar).text.contains("Connect a bank"))
        XCTAssertTrue(BudgetLeftAnswer(snapshot: snapshot([]), category: nil, now: now, calendar: calendar).text.contains("haven't set any budgets"))
        let lastMonths = BudgetLeftAnswer(snapshot: snapshot(statuses, month: 2), category: nil, now: now, calendar: calendar)
        XCTAssertEqual(lastMonths.remainingMinor, 0)
        XCTAssertTrue(lastMonths.text.contains("up to date"), "February's figures aren't March's")
    }

    func testEveryBudgetCategoryCanBeAskedAbout() {
        XCTAssertEqual(BudgetCategoryOption.all.map(\.spendCategory), BudgetCalculator.budgetableCategories)
        XCTAssertEqual(BudgetCategoryOption.all.first?.id, "groceries", "Same ids as the fixed list had")
    }

    func testTheUsersOwnCategoriesCanBeAskedAboutByName() async throws {
        let pets = CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)
        CustomCategories.load(from: UserDefaults(suiteName: "SpendingAnswerTests.\(UUID().uuidString)")!)
        CustomCategories.replace(with: [pets])
        defer { CustomCategories.replace(with: []) }

        let query = BudgetCategoryQuery()
        let suggested = try await query.suggestedEntities()
        XCTAssertTrue(suggested.contains { $0.id == "custom-pets" && $0.name == "Pets" })
        let matching = try await query.entities(matching: "pet")
        XCTAssertEqual(matching.map(\.id), ["custom-pets"])
        let found = try await query.entities(for: ["custom-pets", "coffee", "gone"])
        XCTAssertEqual(found.map(\.spendCategory), [pets.category, .coffee])

        CustomCategories.replace(with: [CustomCategory(id: "custom-pets", name: "Dog", symbolName: "pawprint", colorHex: 0x30A46C)])
        let renamed = try await query.entities(for: ["custom-pets"])
        XCTAssertEqual(renamed.first?.name, "Dog", "Renames show up")
        CustomCategories.replace(with: [])
        let deleted = try await query.entities(for: ["custom-pets"])
        XCTAssertTrue(deleted.isEmpty, "Deleted categories can't be chosen")
    }

    func testABudgetInTheUsersOwnCategoryIsAnsweredByItsName() {
        let pets = CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)
        CustomCategories.load(from: UserDefaults(suiteName: "SpendingAnswerTests.\(UUID().uuidString)")!)
        CustomCategories.replace(with: [pets])
        defer { CustomCategories.replace(with: []) }
        let now = date(3, 20)
        let statuses = [BudgetStatus(category: pets.category, limitMinor: 5_000, spentMinor: 2_000)]
        XCTAssertEqual(BudgetLeftAnswer(snapshot: snapshot(statuses), category: pets.category, now: now, calendar: calendar).text,
                       "You have £30.00 left of your £50.00 Pets budget this month.")
    }
}

final class UpcomingPaymentsAnswerTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: 3, day: day, hour: hour))!
    }

    private func snapshot(_ upcoming: [WidgetSnapshot.UpcomingPayment]?, connected: Bool = true) -> WidgetSnapshot {
        WidgetSnapshot(day: calendar.startOfDay(for: date(4)), generatedAt: date(4), totalSpentMinor: 0, transactionCount: 0,
                       latest: [], hasBankConnection: connected, needsReconnect: false, upcoming: upcoming)
    }

    func testPaymentsInTheNextSevenDays() {
        let now = date(4, 9)   // Monday
        let netflix = WidgetSnapshot.UpcomingPayment(merchant: "Netflix", amountMinor: 1_099, date: date(5, 0))
        let gym = WidgetSnapshot.UpcomingPayment(merchant: "Gym", amountMinor: 3_000, date: date(4, 0))
        let past = WidgetSnapshot.UpcomingPayment(merchant: "Old", amountMinor: 999, date: date(2, 0))
        let later = WidgetSnapshot.UpcomingPayment(merchant: "Later", amountMinor: 999, date: date(20, 0))

        let two = UpcomingPaymentsAnswer(snapshot: snapshot([netflix, gym, past, later]), now: now, calendar: calendar)
        XCTAssertEqual(two.totalMinor, 4_099)
        XCTAssertEqual(two.text, "2 regular payments are expected in the next 7 days, about £40.99 in total: Gym (£30.00) today and Netflix (£10.99) tomorrow.")

        let one = UpcomingPaymentsAnswer(snapshot: snapshot([netflix]), now: now, calendar: calendar)
        XCTAssertEqual(one.text, "One regular payment is expected in the next 7 days: Netflix (£10.99) tomorrow.")

        let friday = WidgetSnapshot.UpcomingPayment(merchant: "Spotify", amountMinor: 1_199, date: date(8, 0))
        XCTAssertTrue(UpcomingPaymentsAnswer(snapshot: snapshot([friday]), now: now, calendar: calendar).text.contains("Spotify (£11.99) on "))
    }

    func testNothingToAnswerFrom() {
        let now = date(4)
        XCTAssertEqual(UpcomingPaymentsAnswer(snapshot: snapshot([]), now: now, calendar: calendar).text,
                       "No regular payments are expected in the next 7 days.")
        XCTAssertTrue(UpcomingPaymentsAnswer(snapshot: snapshot(nil), now: now, calendar: calendar).text.contains("up to date"),
                      "Written by an earlier version")
        XCTAssertTrue(UpcomingPaymentsAnswer(snapshot: nil, now: now, calendar: calendar).text.contains("Connect a bank"))
        XCTAssertEqual(UpcomingPaymentsAnswer(snapshot: snapshot([], connected: false), now: now, calendar: calendar).totalMinor, 0)
    }
}

final class MonthSpendingAnswerTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))!
    }

    private func snapshot(_ month: WidgetSnapshot.MonthTotal?, connected: Bool = true, needsReconnect: Bool = false) -> WidgetSnapshot {
        WidgetSnapshot(day: calendar.startOfDay(for: date(3, 10)), generatedAt: date(3, 10), totalSpentMinor: 0, transactionCount: 0,
                       latest: [], hasBankConnection: connected, needsReconnect: needsReconnect, monthTotal: month)
    }

    func testThisMonthSoFar() {
        let march = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(3, 1)), spentMinor: 45_678)
        let answer = MonthSpendingAnswer(snapshot: snapshot(march), now: date(3, 12), calendar: calendar)
        XCTAssertEqual(answer.totalMinor, 45_678)
        XCTAssertTrue(answer.text.hasPrefix("You've spent £456.78 so far in "), answer.text)

        let nothing = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 0)
        XCTAssertTrue(MonthSpendingAnswer(snapshot: snapshot(nothing), now: date(3, 12), calendar: calendar).text
            .hasPrefix("You haven't spent anything yet in "))
        XCTAssertTrue(MonthSpendingAnswer(snapshot: snapshot(march, needsReconnect: true), now: date(3, 12), calendar: calendar).text
            .contains("renewing"))
        XCTAssertFalse(answer.text.contains("Most on"), "An earlier version's snapshot has no top category")

        let withTop = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 45_678, topCategory: SpendCategory.groceries.rawValue,
                                                topCategoryMinor: 20_000)
        XCTAssertTrue(MonthSpendingAnswer(snapshot: snapshot(withTop), now: date(3, 12), calendar: calendar).text
            .hasSuffix("Most on \(SpendCategory.groceries.displayName) (£200.00)."))
    }

    func testSiriRegularPayments() {
        let march = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(3, 1)), spentMinor: 30_000,
                                              regularPaymentsMonthlyMinor: 4_599, regularPaymentsCount: 3)
        let answer = RegularPaymentsAnswer(snapshot: snapshot(march), now: date(3, 12), calendar: calendar)
        XCTAssertEqual(answer.monthlyMinor, 4_599)
        XCTAssertEqual(answer.text, "Your 3 regular payments cost about £45.99 a month.")
        let one = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 0, regularPaymentsMonthlyMinor: 999, regularPaymentsCount: 1)
        XCTAssertEqual(RegularPaymentsAnswer(snapshot: snapshot(one), now: date(3, 12), calendar: calendar).text,
                       "Your one regular payment costs about £9.99 a month.")
        let none = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 0, regularPaymentsMonthlyMinor: 0, regularPaymentsCount: 0)
        XCTAssertTrue(RegularPaymentsAnswer(snapshot: snapshot(none), now: date(3, 12), calendar: calendar).text.contains("hasn't found"))
        let older = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 30_000)
        XCTAssertTrue(RegularPaymentsAnswer(snapshot: snapshot(older), now: date(3, 12), calendar: calendar).text.contains("up to date"),
                      "An earlier version's snapshot")
        XCTAssertTrue(RegularPaymentsAnswer(snapshot: snapshot(march), now: date(4, 2), calendar: calendar).text.contains("up to date"))
        XCTAssertTrue(RegularPaymentsAnswer(snapshot: snapshot(march, connected: false), now: date(3, 12), calendar: calendar).text
            .contains("Connect a bank"))
    }

    func testSiriSpentThisWeek() {
        var withWeek = snapshot(nil)
        withWeek.recentDays = WidgetSnapshot.RecentDays(day: calendar.startOfDay(for: date(3, 10)), yesterdayMinor: nil,
                                                        typicalDayMinor: nil, thisWeekMinor: 4_250)
        let answer = WeekSpendingAnswer(snapshot: withWeek, now: date(3, 10), calendar: calendar)
        XCTAssertEqual(answer.totalMinor, 4_250)
        XCTAssertEqual(answer.text, "You've spent £42.50 so far this week.")
        XCTAssertTrue(WeekSpendingAnswer(snapshot: withWeek, now: date(3, 11), calendar: calendar).text.contains("up to date"),
                      "Worked out yesterday")
        withWeek.recentDays?.thisWeekMinor = 0
        XCTAssertEqual(WeekSpendingAnswer(snapshot: withWeek, now: date(3, 10), calendar: calendar).text,
                       "You haven't spent anything yet this week.")
        withWeek.recentDays?.thisWeekMinor = nil
        XCTAssertTrue(WeekSpendingAnswer(snapshot: withWeek, now: date(3, 10), calendar: calendar).text.contains("up to date"),
                      "An earlier version's snapshot has no week")
        XCTAssertTrue(WeekSpendingAnswer(snapshot: nil, now: date(3, 10), calendar: calendar).text.contains("Connect a bank"))
    }

    func testSiriBiggestPurchaseThisMonth() {
        let march = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(3, 1)), spentMinor: 30_000,
                                              biggestPurchaseMerchant: "Currys", biggestPurchaseMinor: 6_000,
                                              biggestPurchaseDate: date(3, 4))
        let answer = BiggestPurchaseAnswer(snapshot: snapshot(march), now: date(3, 12), calendar: calendar)
        XCTAssertEqual(answer.amountMinor, 6_000)
        XCTAssertTrue(answer.text.hasPrefix("Your biggest purchase in "), answer.text)
        XCTAssertTrue(answer.text.contains("£60.00 at Currys"), answer.text)

        let nothing = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 0)
        XCTAssertTrue(BiggestPurchaseAnswer(snapshot: snapshot(nothing), now: date(3, 12), calendar: calendar).text
            .hasPrefix("You haven't spent anything yet in "))
        let older = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 30_000)
        XCTAssertTrue(BiggestPurchaseAnswer(snapshot: snapshot(older), now: date(3, 12), calendar: calendar).text
            .contains("up to date"), "An earlier version's snapshot has no biggest purchase")
        XCTAssertTrue(BiggestPurchaseAnswer(snapshot: snapshot(march), now: date(4, 2), calendar: calendar).text.contains("up to date"))
        XCTAssertTrue(BiggestPurchaseAnswer(snapshot: snapshot(march, connected: false), now: date(3, 12), calendar: calendar).text
            .contains("Connect a bank"))
        XCTAssertTrue(BiggestPurchaseAnswer(snapshot: snapshot(march, needsReconnect: true), now: date(3, 12), calendar: calendar).text
            .contains("renewing"))
    }

    func testSiriSpentOnACategoryThisMonth() {
        let march = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(3, 1)), spentMinor: 30_000,
                                              byCategory: [SpendCategory.groceries.rawValue: 12_345])
        let groceries = CategoryMonthAnswer(snapshot: snapshot(march), category: .groceries, now: date(3, 12), calendar: calendar)
        XCTAssertEqual(groceries.totalMinor, 12_345)
        XCTAssertEqual(groceries.text, "You've spent £123.45 on \(SpendCategory.groceries.displayName) so far this month.")
        XCTAssertEqual(CategoryMonthAnswer(snapshot: snapshot(march), category: .coffee, now: date(3, 12), calendar: calendar).text,
                       "You haven't spent anything on \(SpendCategory.coffee.displayName) this month.")
        let older = WidgetSnapshot.MonthTotal(month: march.month, spentMinor: 30_000)
        XCTAssertTrue(CategoryMonthAnswer(snapshot: snapshot(older), category: .coffee, now: date(3, 12), calendar: calendar).text
            .contains("up to date"), "An earlier version's snapshot has no categories")
        XCTAssertTrue(CategoryMonthAnswer(snapshot: snapshot(march), category: .coffee, now: date(4, 2), calendar: calendar).text
            .contains("up to date"), "Last month's figures")
    }

    func testNothingToAnswerFrom() {
        let february = WidgetSnapshot.MonthTotal(month: calendar.startOfDay(for: date(2, 1)), spentMinor: 9_999)
        let stale = MonthSpendingAnswer(snapshot: snapshot(february), now: date(3, 12), calendar: calendar)
        XCTAssertEqual(stale.totalMinor, 0, "February's total isn't March's")
        XCTAssertTrue(stale.text.contains("up to date"))
        XCTAssertTrue(MonthSpendingAnswer(snapshot: snapshot(nil), now: date(3, 12), calendar: calendar).text.contains("up to date"))
        XCTAssertTrue(MonthSpendingAnswer(snapshot: nil, now: date(3, 12), calendar: calendar).text.contains("Connect a bank"))
    }
}
