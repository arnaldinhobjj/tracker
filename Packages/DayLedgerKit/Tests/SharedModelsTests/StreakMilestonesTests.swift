@testable import SharedModels
import XCTest

final class StreakMilestonesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ pence: Int, _ at: Date) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: false)
    }

    func testNoBadgesBeforeSevenDays() {
        let milestones = StreakMilestones(currentDays: 6, bestDays: 6, isTodaySafe: true)
        XCTAssertEqual(milestones.badges.map(\.days), [7, 30, 100])
        XCTAssertEqual(milestones.badges.map(\.isEarned), [false, false, false])
        XCTAssertEqual(milestones.earnedCount, 0)
        XCTAssertEqual(milestones.nextBadgeDays, 7)
        XCTAssertEqual(milestones.daysToNextBadge, 1)
        XCTAssertEqual(milestones.progressToNextBadge ?? 0, 6.0 / 7.0, accuracy: 0.0001)
        XCTAssertTrue(milestones.isBestRun)
    }

    func testBadgesAreEarnedExactlyAtSevenThirtyAndAHundredDays() {
        XCTAssertEqual(StreakMilestones(currentDays: 7, bestDays: 7, isTodaySafe: true).badges.map(\.isEarned), [true, false, false])
        XCTAssertEqual(StreakMilestones(currentDays: 29, bestDays: 29, isTodaySafe: true).badges.map(\.isEarned), [true, false, false])
        XCTAssertEqual(StreakMilestones(currentDays: 30, bestDays: 30, isTodaySafe: true).badges.map(\.isEarned), [true, true, false])
        XCTAssertEqual(StreakMilestones(currentDays: 99, bestDays: 99, isTodaySafe: true).badges.map(\.isEarned), [true, true, false])
        XCTAssertEqual(StreakMilestones(currentDays: 100, bestDays: 100, isTodaySafe: true).badges.map(\.isEarned), [true, true, true])
    }

    func testABadgeStaysEarnedAfterTheRunEnds() {
        let milestones = StreakMilestones(currentDays: 2, bestDays: 34, isTodaySafe: true)
        XCTAssertEqual(milestones.badges.map(\.isEarned), [true, true, false])
        XCTAssertEqual(milestones.badges.map(\.isHeldNow), [false, false, false])
        XCTAssertFalse(milestones.isBestRun)
        // The next badge is counted from the run going on now.
        XCTAssertEqual(milestones.nextBadgeDays, 100)
        XCTAssertEqual(milestones.daysToNextBadge, 98)
    }

    func testHeldNowFollowsTheCurrentRun() {
        let milestones = StreakMilestones(currentDays: 31, bestDays: 60, isTodaySafe: true)
        XCTAssertEqual(milestones.badges.map(\.isHeldNow), [true, true, false])
    }

    func testAllBadgesEarnedLeavesNothingNext() {
        let milestones = StreakMilestones(currentDays: 140, bestDays: 140, isTodaySafe: true)
        XCTAssertEqual(milestones.earnedCount, 3)
        XCTAssertNil(milestones.nextBadgeDays)
        XCTAssertNil(milestones.daysToNextBadge)
        XCTAssertNil(milestones.progressToNextBadge)
    }

    func testNoRunIsNotABestRun() {
        let milestones = StreakMilestones(currentDays: 0, bestDays: 0, isTodaySafe: false)
        XCTAssertFalse(milestones.isBestRun)
        XCTAssertEqual(milestones.daysToNextBadge, 7)
        XCTAssertEqual(milestones.progressToNextBadge, 0)
    }

    func testBestIsNeverLessThanCurrentAndNothingIsNegative() {
        let milestones = StreakMilestones(currentDays: 9, bestDays: 4, isTodaySafe: true)
        XCTAssertEqual(milestones.bestDays, 9)
        XCTAssertEqual(StreakMilestones(currentDays: -3, bestDays: -1, isTodaySafe: true),
                       StreakMilestones(currentDays: 0, bestDays: 0, isTodaySafe: true))
    }

    func testComesFromTheUnderBudgetStreak() {
        let streak = UnderBudgetStreak(currentDays: 8, bestDays: 12, todayAllowanceMinor: 1_000, todaySpentMinor: 1_200)
        let milestones = StreakMilestones(streak)
        XCTAssertEqual(milestones.currentDays, 8)
        XCTAssertEqual(milestones.bestDays, 12)
        XCTAssertFalse(milestones.isTodaySafe)
    }

    func testMakeCountsTheSameRunAsTheWidget() throws {
        // £300 of budgets in April (£10 a day to start with). £5 on the 1st, nothing after: eight
        // finished days by the 9th.
        let budgets: [SpendCategory: Int] = [.groceries: 30_000]
        let transactions = [tx(500, date(4, 1))]
        let milestones = try XCTUnwrap(StreakMilestones.make(from: transactions, budgets: budgets, now: date(4, 9), calendar: calendar))
        let widget = try XCTUnwrap(WidgetSnapshot.Streak.make(from: transactions, budgets: budgets, now: date(4, 9), calendar: calendar))
        XCTAssertEqual(milestones.currentDays, 8)
        XCTAssertEqual(milestones.currentDays, widget.currentDays)
        XCTAssertEqual(milestones.bestDays, widget.bestDays)
        XCTAssertTrue(milestones.isTodaySafe)
        XCTAssertEqual(milestones.badges.map(\.isEarned), [true, false, false])
        XCTAssertEqual(milestones.daysToNextBadge, 22)
    }

    func testMakeKeepsABadgeFromAnEarlierRun() throws {
        // Eight good days, then £200 on the 9th (far over), then a fresh run.
        let budgets: [SpendCategory: Int] = [.groceries: 30_000]
        let transactions = [tx(500, date(4, 1)), tx(20_000, date(4, 9))]
        let milestones = try XCTUnwrap(StreakMilestones.make(from: transactions, budgets: budgets, now: date(4, 12), calendar: calendar))
        XCTAssertEqual(milestones.currentDays, 2)
        XCTAssertEqual(milestones.bestDays, 8)
        XCTAssertEqual(milestones.badges.map(\.isEarned), [true, false, false])
        XCTAssertEqual(milestones.badges.map(\.isHeldNow), [false, false, false])
    }

    func testMakeIsNilWithoutBudgetsOrTransactions() {
        XCTAssertNil(StreakMilestones.make(from: [tx(500, date(4, 1))], budgets: [:], now: date(4, 3), calendar: calendar))
        XCTAssertNil(StreakMilestones.make(from: [], budgets: [.groceries: 30_000], now: date(4, 3), calendar: calendar))
    }
}
