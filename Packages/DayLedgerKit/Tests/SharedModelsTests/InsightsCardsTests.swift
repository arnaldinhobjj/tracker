@testable import SharedModels
import XCTest

final class InsightsCardsTests: XCTestCase {
    func testCardsAreInTheOrderTheyAreShown() {
        XCTAssertEqual(InsightsCard.allCases, [.thisMonth, .categories, .habits, .budgets, .regularPayments])
    }

    func testPreviewKeepsTheFirstFewAndCountsTheRest() {
        XCTAssertEqual(InsightsCards.preview([1, 2, 3, 4, 5]), CardPreview(shown: [1, 2, 3], hiddenCount: 2))
        XCTAssertEqual(InsightsCards.preview([1, 2]), CardPreview(shown: [1, 2], hiddenCount: 0))
        XCTAssertEqual(InsightsCards.preview([Int]()), CardPreview(shown: [], hiddenCount: 0))
        XCTAssertEqual(InsightsCards.preview([1, 2, 3], limit: 0), CardPreview(shown: [], hiddenCount: 3))
        XCTAssertEqual(InsightsCards.preview([1, 2, 3], limit: -1), CardPreview(shown: [], hiddenCount: 3))
    }

    func testCategoriesShowTheBiggestAndSumTheRest() {
        let spending = [CategorySpend(category: .coffee, amountMinor: 500), CategorySpend(category: .groceries, amountMinor: 9_000),
                        CategorySpend(category: .transport, amountMinor: 3_000), CategorySpend(category: .shopping, amountMinor: 0),
                        CategorySpend(category: .bills, amountMinor: 4_000), CategorySpend(category: .health, amountMinor: -200),
                        CategorySpend(category: .travel, amountMinor: 1_500)]
        let summary = InsightsCards.categories(spending)
        XCTAssertEqual(summary.shown.map(\.category), [.groceries, .bills, .transport])
        XCTAssertEqual(summary.otherCount, 2, "Categories with nothing spent (or only refunds) aren't counted")
        XCTAssertEqual(summary.otherMinor, 2_000)
        XCTAssertEqual(summary.totalMinor, 18_000)
    }

    func testCategoriesWithFewOrNone() {
        let two = InsightsCards.categories([CategorySpend(category: .coffee, amountMinor: 500),
                                            CategorySpend(category: .groceries, amountMinor: 500)])
        XCTAssertEqual(two.shown.map(\.category), [.coffee, .groceries], "The same amount keeps its order")
        XCTAssertEqual(two.otherCount, 0)
        XCTAssertEqual(two.otherMinor, 0)
        XCTAssertEqual(InsightsCards.categories([]), CategoryCardSummary(shown: [], otherCount: 0, otherMinor: 0, totalMinor: 0))
    }

    func testBudgetsShowTheOnesOverFirst() {
        let statuses = [BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 5_000),
                        BudgetStatus(category: .coffee, limitMinor: 2_000, spentMinor: 2_500),
                        BudgetStatus(category: .transport, limitMinor: 10_000, spentMinor: 9_000),
                        BudgetStatus(category: .eatingOut, limitMinor: 10_000, spentMinor: 14_000),
                        BudgetStatus(category: .shopping, limitMinor: 10_000, spentMinor: 6_000)]
        let summary = InsightsCards.budgets(statuses)
        XCTAssertEqual(summary.shown.map(\.category), [.eatingOut, .coffee, .transport],
                       "Most over first (£40 over before £5 over), then the one near its limit")
        XCTAssertEqual(summary.hiddenCount, 2)
        XCTAssertEqual(summary.overCount, 2)
        XCTAssertEqual(summary.nearLimitCount, 1)
        XCTAssertEqual(summary.onTrackCount, 2)

        let all = InsightsCards.budgets(statuses, limit: 10)
        XCTAssertEqual(all.shown.map(\.category), [.eatingOut, .coffee, .transport, .shopping, .groceries])
        XCTAssertEqual(all.hiddenCount, 0)
    }

    func testBudgetsWithNone() {
        XCTAssertEqual(InsightsCards.budgets([]),
                       BudgetCardSummary(shown: [], hiddenCount: 0, overCount: 0, nearLimitCount: 0, onTrackCount: 0))
    }

    func testBudgetsOrderIsStableForEqualUse() {
        let statuses = [BudgetStatus(category: .transport, limitMinor: 10_000, spentMinor: 1_000),
                        BudgetStatus(category: .coffee, limitMinor: 10_000, spentMinor: 1_000)]
        XCTAssertEqual(InsightsCards.budgets(statuses).shown.map(\.category), [.coffee, .transport])
        XCTAssertEqual(InsightsCards.budgets(statuses.reversed()).shown.map(\.category), [.coffee, .transport])
    }

    func testHabitsPickTheDearestDayAndPartOfTheDay() {
        let weekdays = [WeekdaySpend(weekday: 2, averageMinor: 1_000), WeekdaySpend(weekday: 6, averageMinor: 4_000),
                        WeekdaySpend(weekday: 7, averageMinor: 4_000), WeekdaySpend(weekday: 1, averageMinor: 0)]
        let parts = [TimeOfDaySpend(part: .morning, amountMinor: 2_000, paymentCount: 4),
                     TimeOfDaySpend(part: .afternoon, amountMinor: 0, paymentCount: 0),
                     TimeOfDaySpend(part: .evening, amountMinor: 6_000, paymentCount: 2),
                     TimeOfDaySpend(part: .night, amountMinor: 0, paymentCount: 0)]
        let split = WeekendSplit(weekendMinor: 8_000, weekendDays: 4, weekdayMinor: 10_000, weekdayDays: 10)
        let habits = InsightsCards.habits(weekdayAverages: weekdays, timeOfDay: parts, weekendSplit: split)
        XCTAssertEqual(habits.busiestWeekday?.weekday, 6, "A tie goes to the earlier day")
        XCTAssertEqual(habits.busiestPart?.part, .evening)
        XCTAssertEqual(habits.weekend, .init(weekendPerDayMinor: 2_000, weekdayPerDayMinor: 1_000))
        XCTAssertFalse(habits.isEmpty)
    }

    func testHabitsWithNothingToShow() {
        let quiet = InsightsCards.habits(weekdayAverages: [WeekdaySpend(weekday: 2, averageMinor: 0)],
                                         timeOfDay: [TimeOfDaySpend(part: .morning, amountMinor: 0, paymentCount: 0)],
                                         weekendSplit: WeekendSplit(weekendMinor: 0, weekendDays: 2, weekdayMinor: 0, weekdayDays: 5))
        XCTAssertTrue(quiet.isEmpty)
        XCTAssertTrue(InsightsCards.habits(weekdayAverages: [], timeOfDay: [], weekendSplit: nil).isEmpty)

        // A month that has only had weekdays so far has nothing to compare a weekend with.
        let weekdaysOnly = InsightsCards.habits(weekdayAverages: [], timeOfDay: [],
                                                weekendSplit: WeekendSplit(weekendMinor: 0, weekendDays: 0, weekdayMinor: 5_000, weekdayDays: 3))
        XCTAssertNil(weekdaysOnly.weekend)
    }
}
