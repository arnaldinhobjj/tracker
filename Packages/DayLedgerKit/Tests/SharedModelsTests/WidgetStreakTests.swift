@testable import SharedModels
import XCTest

final class WidgetStreakTests: XCTestCase {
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

    private func make(_ transactions: [BankTransaction], now: Date) -> WidgetSnapshot.Streak? {
        WidgetSnapshot.Streak.make(from: transactions, budgets: budgets, now: now, calendar: calendar)
    }

    func testMakeCarriesTheStreakAndTodaysRoom() {
        // 1st: £5 of £10. 2nd: nothing. 3rd: £8. Today is the 4th with £3 spent.
        let streak = make([tx(500, date(4, 1)), tx(800, date(4, 3)), tx(300, date(4, 4, 9))], now: date(4, 4))
        XCTAssertEqual(streak?.day, calendar.startOfDay(for: date(4, 4)))
        XCTAssertEqual(streak?.currentDays, 3)
        XCTAssertEqual(streak?.bestDays, 3)
        XCTAssertEqual(streak?.isTodaySafe, true)
        // £287 left over 27 days, less the £3 spent.
        XCTAssertEqual(streak?.todayLeftMinor, 28_700 / 27 - 300)
        XCTAssertEqual(streak?.daysIfTodayHolds, 4)
    }

    func testMakeEndsTheRunOnceTodayIsOver() {
        let streak = make([tx(500, date(4, 1)), tx(5_000, date(4, 4, 9))], now: date(4, 4))
        XCTAssertEqual(streak?.currentDays, 0)
        XCTAssertEqual(streak?.bestDays, 3)
        XCTAssertEqual(streak?.isTodaySafe, false)
        XCTAssertEqual(streak?.todayLeftMinor, 0)
        XCTAssertEqual(streak?.daysIfTodayHolds, 0)
    }

    func testMakeIsNilWithoutBudgetsOrTransactions() {
        XCTAssertNil(WidgetSnapshot.Streak.make(from: [tx(500, date(4, 1))], budgets: [:], now: date(4, 3), calendar: calendar))
        XCTAssertNil(make([], now: date(4, 3)))
    }

    func testHistoryStartsAtTheFirstOfTheMonthElevenMonthsBack() {
        let start = WidgetSnapshot.Streak.historyStart(now: date(4, 17), calendar: calendar)
        XCTAssertEqual(start, calendar.date(from: DateComponents(year: 2023, month: 5, day: 1)))
    }

    /// Starting the history at the first of a month gives the same run as the whole history.
    func testHistoryFromAMonthStartGivesTheSameCurrentRun() {
        let all = [tx(40_000, date(2, 10)), tx(900, date(3, 28)), tx(500, date(4, 2)), tx(200, date(4, 4, 9))]
        let recent = all.filter { $0.timestamp >= calendar.date(from: DateComponents(year: 2024, month: 4, day: 1))! }
        let whole = make(all, now: date(4, 4))
        let fromApril = make(recent, now: date(4, 4))
        XCTAssertEqual(whole?.todayLeftMinor, fromApril?.todayLeftMinor)
        XCTAssertEqual(whole?.isTodaySafe, fromApril?.isTodaySafe)
        // The whole history also counts March's days; April's alone start on the 2nd.
        XCTAssertEqual(fromApril?.currentDays, 2)
        XCTAssertGreaterThan(whole?.currentDays ?? 0, 2)
    }

    /// Quiet days at the start of the history window count, so the run doesn't shrink when the
    /// window moves on a month.
    func testCountingFromKeepsQuietDaysBeforeTheFirstTransactionGiven() {
        // The window starts on 1 March; its only transaction is a safe one on 10 March.
        let windowStart = calendar.date(from: DateComponents(year: 2024, month: 3, day: 1))!
        let inWindow = [tx(300, date(3, 10))]
        XCTAssertEqual(make(inWindow, now: date(4, 4))?.currentDays, 25, "Without it, counting starts on the 10th")
        let counted = WidgetSnapshot.Streak.make(from: inWindow, budgets: budgets, now: date(4, 4),
                                                 countingFrom: windowStart, calendar: calendar)
        XCTAssertEqual(counted?.currentDays, 34, "1 March to 3 April")
        XCTAssertEqual(counted?.bestDays, 34)
        XCTAssertEqual(counted?.todayLeftMinor, make(inWindow, now: date(4, 4))?.todayLeftMinor)
        // A start after the first transaction, or after now, changes nothing.
        XCTAssertEqual(WidgetSnapshot.Streak.make(from: inWindow, budgets: budgets, now: date(4, 4),
                                                  countingFrom: date(3, 20), calendar: calendar)?.currentDays, 25)
        XCTAssertEqual(WidgetSnapshot.Streak.make(from: [tx(300, date(4, 20))], budgets: budgets, now: date(4, 4),
                                                  countingFrom: date(4, 10), calendar: calendar), nil)
        // No transactions at all is still no streak.
        XCTAssertNil(WidgetSnapshot.Streak.make(from: [], budgets: budgets, now: date(4, 4),
                                                countingFrom: windowStart, calendar: calendar))
    }

    func testDisplayedOnTheSameDayIsUnchanged() {
        let streak = WidgetSnapshot.Streak(day: calendar.startOfDay(for: date(4, 4)), currentDays: 3, bestDays: 6,
                                           isTodaySafe: true, todayLeftMinor: 700)
        XCTAssertEqual(streak.displayed(at: date(4, 4, 23), calendar: calendar), streak)
        // A clock set back never rewinds the run.
        XCTAssertEqual(streak.displayed(at: date(4, 3), calendar: calendar), streak)
    }

    func testDisplayedAfterMidnightAddsASafeDay() {
        let streak = WidgetSnapshot.Streak(day: calendar.startOfDay(for: date(4, 4)), currentDays: 3, bestDays: 3,
                                           isTodaySafe: true, todayLeftMinor: 700)
        let tomorrow = streak.displayed(at: date(4, 5, 0), calendar: calendar)
        XCTAssertEqual(tomorrow.day, calendar.startOfDay(for: date(4, 5)))
        XCTAssertEqual(tomorrow.currentDays, 4)
        XCTAssertEqual(tomorrow.bestDays, 4, "A run that passes the best becomes the best")
        XCTAssertTrue(tomorrow.isTodaySafe)
        XCTAssertNil(tomorrow.todayLeftMinor, "The new day's allowance isn't known until the app works it out")
        // Three days on, with nothing new from the app: the 4th, 5th and 6th all count.
        XCTAssertEqual(streak.displayed(at: date(4, 7), calendar: calendar).currentDays, 6)
    }

    func testDisplayedAfterMidnightStartsAgainWhenTodayWentOver() {
        let streak = WidgetSnapshot.Streak(day: calendar.startOfDay(for: date(4, 4)), currentDays: 0, bestDays: 9,
                                           isTodaySafe: false, todayLeftMinor: 0)
        let tomorrow = streak.displayed(at: date(4, 5), calendar: calendar)
        XCTAssertEqual(tomorrow.currentDays, 0)
        XCTAssertEqual(tomorrow.bestDays, 9)
        XCTAssertTrue(tomorrow.isTodaySafe)
        XCTAssertEqual(streak.displayed(at: date(4, 6), calendar: calendar).currentDays, 1)
    }

    /// What the widget shows after a night without the app must match what the app works out
    /// from the same transactions the next day.
    func testDisplayedMatchesWhatTheAppWorksOutTheNextDay() {
        let transactions = [tx(500, date(4, 1)), tx(800, date(4, 3)), tx(300, date(4, 4, 9))]
        let written = make(transactions, now: date(4, 4))
        let rolled = written?.displayed(at: date(4, 6), calendar: calendar)
        let fresh = make(transactions, now: date(4, 6))
        XCTAssertEqual(rolled?.currentDays, fresh?.currentDays)
        XCTAssertEqual(rolled?.bestDays, fresh?.bestDays)
        XCTAssertEqual(rolled?.isTodaySafe, fresh?.isTodaySafe)
    }

    func testSnapshotCarriesTheStreakAndReloadsTheWidgetWhenItChanges() {
        let streak = WidgetSnapshot.Streak(day: calendar.startOfDay(for: date(4, 4)), currentDays: 3, bestDays: 3,
                                           isTodaySafe: true, todayLeftMinor: 700)
        let with = WidgetSnapshot.make(from: [], now: date(4, 4), calendar: calendar, hasBankConnection: true,
                                       needsReconnect: false, streak: streak)
        let without = WidgetSnapshot.make(from: [], now: date(4, 4), calendar: calendar, hasBankConnection: true,
                                          needsReconnect: false)
        XCTAssertEqual(with.displayedStreak(at: date(4, 5), calendar: calendar)?.currentDays, 4)
        XCTAssertNil(without.displayedStreak(at: date(4, 4), calendar: calendar))
        XCTAssertFalse(with.widgetLooksTheSame(as: without), "The streak widget shows it, so a change must reload")
        XCTAssertFalse(with.hasSameContent(as: without))
    }

    func testSnapshotsFromEarlierVersionsDecodeWithoutAStreak() throws {
        let snapshot = WidgetSnapshot.make(from: [], now: date(4, 4), calendar: calendar, hasBankConnection: true,
                                           needsReconnect: false,
                                           streak: WidgetSnapshot.Streak(day: date(4, 4), currentDays: 1, bestDays: 1,
                                                                         isTodaySafe: true, todayLeftMinor: nil))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        XCTAssertNotNil(json["streak"])
        json["streak"] = nil
        let old = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.streak)
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(snapshot)), snapshot)
    }

    func testPlaceholderHasAStreakForTheGallery() {
        XCTAssertEqual(WidgetSnapshot.streakPlaceholder.streak?.currentDays, 5)
        XCTAssertNil(WidgetSnapshot.placeholder.streak)
        XCTAssertNotEqual(WidgetSnapshotStore.streakWidgetKind, WidgetSnapshotStore.widgetKind)
    }
}
