@testable import SharedModels
import XCTest

final class WeeklyReviewTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func payment(_ id: String, _ pence: Int, _ category: SpendCategory = .other, on day: Date? = nil,
                         direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop \(id)", rawDescription: "SHOP \(id)", amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: day ?? date(2026, 12, 10), hasTime: true, isPending: false,
                        isExcludedFromSpending: excluded)
    }

    private func status(_ category: SpendCategory, limit: Int, spent: Int) -> BudgetStatus {
        BudgetStatus(category: category, limitMinor: limit, spentMinor: spent)
    }

    // MARK: The week

    func testTheWeekIsTheSevenDaysEndingToday() {
        let week = WeeklyReview.week(endingOn: date(2026, 12, 13, 18), calendar: calendar)
        XCTAssertEqual(week.start, date(2026, 12, 7, 0))
        XCTAssertEqual(week.end, date(2026, 12, 14, 0))
    }

    func testTheWeekKeepsItsDaysAcrossAClockChange() {
        // Clocks go back on 25 October 2026: that day has 25 hours.
        let week = WeeklyReview.week(endingOn: date(2026, 10, 27, 9), calendar: calendar)
        XCTAssertEqual(week.start, date(2026, 10, 21, 0))
        XCTAssertEqual(week.end, date(2026, 10, 28, 0))
    }

    // MARK: Payments in Other

    func testOnlySpendingStillInOtherIsListedLargestFirst() {
        let listed = WeeklyReview.otherPayments([
            payment("small", 500),
            payment("sorted", 9_000, .groceries),
            payment("large", 4_000),
            payment("refund", 7_000, direction: .credit),
            payment("leftOut", 8_000, excluded: true),
        ])
        XCTAssertEqual(listed.map(\.id), ["large", "small"])
    }

    func testEqualAmountsAreNewestFirst() {
        let listed = WeeklyReview.otherPayments([
            payment("older", 1_000, on: date(2026, 12, 8)),
            payment("newer", 1_000, on: date(2026, 12, 11)),
        ])
        XCTAssertEqual(listed.map(\.id), ["newer", "older"])
    }

    func testALongListIsCutButStillCounted() {
        let many = (1...25).map { payment("p\($0)", $0 * 100) }
        let review = WeeklyReview.make(weekTransactions: many, budgetStatuses: [], goals: [], now: date(2026, 12, 13),
                                       calendar: calendar)
        XCTAssertEqual(review.otherPayments.count, WeeklyReview.otherPaymentLimit)
        XCTAssertEqual(review.otherPaymentCount, 25)
        XCTAssertEqual(review.otherPayments.first?.id, "p25", "The largest are the ones kept")
    }

    // MARK: Budgets

    func testOnlyBudgetsAtEightyPercentOrMoreAreListedOverFirst() {
        let listed = WeeklyReview.budgetsNearLimit([
            status(.groceries, limit: 10_000, spent: 5_000),
            status(.coffee, limit: 2_000, spent: 1_900),
            status(.eatingOut, limit: 10_000, spent: 8_000),
            status(.shopping, limit: 5_000, spent: 5_100),
        ])
        XCTAssertEqual(listed.map(\.category), [.shopping, .coffee, .eatingOut])
    }

    func testABudgetExactlyAtItsLimitIsCloseNotOver() {
        let listed = WeeklyReview.budgetsNearLimit([status(.bills, limit: 4_000, spent: 4_000)])
        XCTAssertEqual(listed.first?.level, .nearLimit)
    }

    // MARK: Goals

    func testGoalsAreInTheOrderTheyNeedAttention() {
        let now = date(2026, 12, 13)
        let goals = [
            SavingsGoal(id: "reached", name: "Bike", targetMinor: 1_000, savedMinor: 1_000, targetDate: date(2026, 11, 1)),
            SavingsGoal(id: "noDate", name: "Rainy day", targetMinor: 1_000),
            SavingsGoal(id: "later", name: "Car", targetMinor: 1_000, targetDate: date(2027, 6, 1)),
            SavingsGoal(id: "overdue", name: "Sofa", targetMinor: 1_000, targetDate: date(2026, 12, 1)),
            SavingsGoal(id: "sooner", name: "Holiday", targetMinor: 1_000, targetDate: date(2027, 2, 1)),
        ]
        XCTAssertEqual(WeeklyReview.goalsInOrder(goals, now: now, calendar: calendar).map(\.id),
                       ["overdue", "sooner", "later", "noDate", "reached"])
    }

    func testGoalsWithNothingToTellThemApartAreByName() {
        let goals = [SavingsGoal(id: "2", name: "Zebra", targetMinor: 1), SavingsGoal(id: "1", name: "Apple", targetMinor: 1)]
        XCTAssertEqual(WeeklyReview.goalsInOrder(goals, now: date(2026, 12, 13), calendar: calendar).map(\.name), ["Apple", "Zebra"])
    }

    // MARK: The whole review

    func testAReviewWithNothingToLookAtIsClearOnEveryStep() {
        let review = WeeklyReview.make(weekTransactions: [payment("a", 500, .coffee)],
                                       budgetStatuses: [status(.coffee, limit: 5_000, spent: 500)], goals: [],
                                       now: date(2026, 12, 13), calendar: calendar)
        for step in WeeklyReviewStep.allCases {
            XCTAssertTrue(review.isClear(step), "\(step)")
        }
        XCTAssertEqual(review.budgetCount, 1, "The budget is set, just not close to its limit")
    }

    func testAReviewListsWhatNeedsALook() {
        let review = WeeklyReview.make(weekTransactions: [payment("a", 500)],
                                       budgetStatuses: [status(.coffee, limit: 1_000, spent: 900)],
                                       goals: [SavingsGoal(name: "Holiday", targetMinor: 50_000)],
                                       now: date(2026, 12, 13), calendar: calendar)
        for step in WeeklyReviewStep.allCases {
            XCTAssertFalse(review.isClear(step), "\(step)")
        }
        XCTAssertEqual(review.week, WeeklyReview.week(endingOn: date(2026, 12, 13), calendar: calendar))
    }

    // MARK: Progress

    func testTheStepsComeInOrderAndTheReviewFinishesAfterTheLast() {
        var progress = WeeklyReviewProgress()
        XCTAssertEqual(progress.step, .otherPayments)
        XCTAssertEqual(progress.stepNumber, 1)
        XCTAssertEqual(progress.stepCount, 3)
        XCTAssertTrue(progress.isFirstStep)

        progress.next()
        XCTAssertEqual(progress.step, .budgets)
        progress.next()
        XCTAssertEqual(progress.step, .goals)
        XCTAssertTrue(progress.isLastStep)
        XCTAssertFalse(progress.isFinished)

        progress.next()
        XCTAssertTrue(progress.isFinished)
        XCTAssertTrue(progress.skipped.isEmpty)
    }

    func testEveryStepCanBeSkipped() {
        var progress = WeeklyReviewProgress()
        progress.skip()
        progress.skip()
        progress.skip()
        XCTAssertTrue(progress.isFinished)
        XCTAssertEqual(progress.skipped, Set(WeeklyReviewStep.allCases))
    }

    func testGoingBackAndDoingASkippedStepNoLongerCountsItAsSkipped() {
        var progress = WeeklyReviewProgress()
        progress.skip()
        XCTAssertEqual(progress.skipped, [.otherPayments])
        progress.back()
        XCTAssertEqual(progress.step, .otherPayments)
        progress.next()
        XCTAssertTrue(progress.skipped.isEmpty)
        XCTAssertEqual(progress.step, .budgets)
    }

    func testBackDoesNothingOnTheFirstStepOrOnceFinished() {
        var progress = WeeklyReviewProgress()
        progress.back()
        XCTAssertEqual(progress.step, .otherPayments)

        progress.next()
        progress.next()
        progress.next()
        progress.back()
        progress.next()
        progress.skip()
        XCTAssertTrue(progress.isFinished)
        XCTAssertEqual(progress.step, .goals)
        XCTAssertTrue(progress.skipped.isEmpty)
    }
}
