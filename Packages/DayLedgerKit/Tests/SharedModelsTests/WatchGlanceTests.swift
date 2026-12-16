@testable import SharedModels
import XCTest

final class WatchGlanceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ pence: Int, _ at: Date, _ category: SpendCategory = .groceries) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false)
    }

    /// April has 30 days: £300 of budgets is £10 a day to start with.
    private let budgets: [SpendCategory: Int] = [.groceries: 30_000]

    private func snapshot(_ transactions: [BankTransaction], now: Date, budgets: [SpendCategory: Int]? = nil) -> WidgetSnapshot {
        let limits = budgets ?? self.budgets
        let streak = limits.isEmpty ? nil
            : WidgetSnapshot.Streak.make(from: transactions, budgets: limits, now: now, calendar: calendar)
        return WidgetSnapshot.make(from: transactions, now: now, calendar: calendar, hasBankConnection: true,
                                   needsReconnect: false, streak: streak)
    }

    private func glance(_ month: Int, _ day: Int, spent: Int = 0, left: Int? = nil,
                        streak: WatchGlance.Streak? = nil) -> WatchGlance {
        WatchGlance(day: calendar.startOfDay(for: date(month, day)), generatedAt: date(month, day), spentTodayMinor: spent,
                    transactionCount: spent > 0 ? 1 : 0, leftTodayMinor: left, streak: streak, hasBankConnection: true)
    }

    // MARK: - From the widget snapshot

    func testCarriesTodaysTotalWhatsLeftAndTheStreak() {
        // 1st: £5 of £10. 2nd: nothing. 3rd: £8. Today is the 4th with £3 spent.
        let now = date(4, 4)
        let source = snapshot([tx(500, date(4, 1)), tx(800, date(4, 3)), tx(300, date(4, 4, 9))], now: now)
        let watch = WatchGlance(snapshot: source, now: now, calendar: calendar)

        XCTAssertEqual(watch.day, calendar.startOfDay(for: now))
        XCTAssertEqual(watch.spentTodayMinor, 300)
        XCTAssertEqual(watch.transactionCount, 1)
        XCTAssertEqual(watch.leftTodayMinor, source.streak?.todayLeftMinor)
        XCTAssertNotNil(watch.leftTodayMinor)
        XCTAssertEqual(watch.streak, WatchGlance.Streak(currentDays: 3, isTodaySafe: true))
        XCTAssertFalse(watch.isOverToday)
        XCTAssertTrue(watch.hasBankConnection)
    }

    func testOverTodayEndsTheStreak() {
        let now = date(4, 2)
        let watch = WatchGlance(snapshot: snapshot([tx(500, date(4, 1)), tx(5_000, date(4, 2, 9))], now: now),
                                now: now, calendar: calendar)
        XCTAssertTrue(watch.isOverToday)
        XCTAssertEqual(watch.streak?.isTodaySafe, false)
        XCTAssertEqual(watch.leftText, "£39.83 over today", "Shows how much today is over")
        XCTAssertEqual(watch.streakText, "Streak ended today")
    }

    func testWithoutBudgetsThereIsNoAllowanceOrStreak() {
        let now = date(4, 4)
        let watch = WatchGlance(snapshot: snapshot([tx(300, date(4, 4, 9))], now: now, budgets: [:]), now: now, calendar: calendar)
        XCTAssertEqual(watch.spentTodayMinor, 300)
        XCTAssertNil(watch.leftTodayMinor)
        XCTAssertNil(watch.streak)
        XCTAssertNil(watch.leftText)
        XCTAssertNil(watch.streakText)
        XCTAssertFalse(watch.isOverToday)
    }

    func testAStaleSnapshotShowsAnEmptyDay() {
        let written = snapshot([tx(300, date(4, 4, 9))], now: date(4, 4))
        let watch = WatchGlance(snapshot: written, now: date(4, 5, 8), calendar: calendar)
        XCTAssertEqual(watch.day, calendar.startOfDay(for: date(4, 5)))
        XCTAssertEqual(watch.spentTodayMinor, 0)
        XCTAssertNil(watch.leftTodayMinor)
    }

    // MARK: - On the watch, after midnight

    func testSameDayIsUnchanged() {
        let sent = glance(4, 4, spent: 300, left: 700, streak: .init(currentDays: 3, isTodaySafe: true))
        XCTAssertEqual(sent.displayed(at: date(4, 4, 23), calendar: calendar), sent)
    }

    func testNextDayStartsEmptyAndASafeDayJoinsTheRun() {
        let sent = glance(4, 4, spent: 300, left: 700, streak: .init(currentDays: 3, isTodaySafe: true))
        let shown = sent.displayed(at: date(4, 5, 7), calendar: calendar)
        XCTAssertEqual(shown.day, calendar.startOfDay(for: date(4, 5)))
        XCTAssertEqual(shown.spentTodayMinor, 0)
        XCTAssertEqual(shown.transactionCount, 0)
        XCTAssertNil(shown.leftTodayMinor)
        XCTAssertEqual(shown.streak, .init(currentDays: 4, isTodaySafe: true))
    }

    func testQuietDaysCountAndAnOverDayRestartsTheRun() {
        let safe = glance(4, 4, streak: .init(currentDays: 3, isTodaySafe: true))
        XCTAssertEqual(safe.displayed(at: date(4, 7), calendar: calendar).streak?.currentDays, 6)
        let over = glance(4, 4, streak: .init(currentDays: 3, isTodaySafe: false))
        XCTAssertEqual(over.displayed(at: date(4, 5), calendar: calendar).streak, .init(currentDays: 0, isTodaySafe: true))
        XCTAssertEqual(over.displayed(at: date(4, 7), calendar: calendar).streak?.currentDays, 2)
    }

    func testMatchesTheStreakWidgetAfterMidnight() {
        let now = date(4, 4)
        let source = snapshot([tx(500, date(4, 1)), tx(800, date(4, 3)), tx(300, date(4, 4, 9))], now: now)
        let later = date(4, 8)
        let onWatch = WatchGlance(snapshot: source, now: now, calendar: calendar).displayed(at: later, calendar: calendar)
        XCTAssertEqual(onWatch.streak?.currentDays, source.displayedStreak(at: later, calendar: calendar)?.currentDays)
    }

    // MARK: - Wording

    func testWording() {
        let sent = glance(4, 4, spent: 2_552, left: 1_840, streak: .init(currentDays: 5, isTodaySafe: true))
        XCTAssertEqual(sent.spentText, "£25.52")
        XCTAssertEqual(sent.leftText, "£18.40 left today")
        XCTAssertEqual(sent.leftShortText, "£18.40")
        XCTAssertEqual(sent.streakText, "5-day streak")
        XCTAssertEqual(glance(4, 4, streak: .init(currentDays: 1, isTodaySafe: true)).streakText, "1-day streak")
        XCTAssertEqual(WatchGlance.money(340), MoneyFormatting.string(minorUnits: 340))
    }

    // MARK: - Sending

    func testApplicationContextRoundTrips() throws {
        let sent = glance(4, 4, spent: 300, left: 700, streak: .init(currentDays: 3, isTodaySafe: true))
        let received = try XCTUnwrap(WatchGlance.fromApplicationContext(WatchGlance.applicationContext(for: sent)))
        XCTAssertEqual(received, sent)
    }

    func testAClearedContextClearsTheWatch() throws {
        let received = try XCTUnwrap(WatchGlance.fromApplicationContext(WatchGlance.applicationContext(for: nil)))
        XCTAssertNil(received)
    }

    func testUnknownContextsAreIgnored() {
        XCTAssertNil(WatchGlance.fromApplicationContext([:]))
        XCTAssertNil(WatchGlance.fromApplicationContext([WatchGlance.versionKey: 99, WatchGlance.contextKey: Data()]))
        XCTAssertNil(WatchGlance.fromApplicationContext([WatchGlance.versionKey: WatchGlance.version,
                                                         WatchGlance.contextKey: Data("nonsense".utf8)]))
    }

    func testSameContentIgnoresWhenItWasWorkedOut() {
        var a = glance(4, 4, spent: 300)
        var b = a
        b.generatedAt = date(4, 4, 18)
        XCTAssertTrue(a.hasSameContent(as: b))
        a.spentTodayMinor = 400
        XCTAssertFalse(a.hasSameContent(as: b))
    }
}
