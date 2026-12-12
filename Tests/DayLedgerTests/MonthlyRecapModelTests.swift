import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class MonthlyRecapModelTests: XCTestCase {
    private let calendar = Calendar.current

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
    }

    /// A model over months of sample transactions up to `now` (or over an empty store).
    private func makeModel(now: Date, defaults: UserDefaults, source: MonthlyRecapModel.Source = .repository,
                           filled: Bool = true) throws -> MonthlyRecapModel {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        if filled {
            try repository.apply(SampleData.transactions(asOf: now, calendar: calendar), refreshedAccountIDs: [])
        }
        let model = MonthlyRecapModel(repository: repository, budgets: { SampleData.budgets }, defaults: defaults,
                                      source: source, now: { now }, calendar: calendar)
        model.reload()
        return model
    }

    // MARK: Model

    func testBannerShowsInTheFirstWeekOnlyButTheRecapStays() throws {
        let early = try makeModel(now: date(2024, 5, 3), defaults: makeDefaults())
        XCTAssertEqual(early.recap?.month, SpendingInsights.month(containing: date(2024, 4, 15), calendar: calendar))
        XCTAssertNotNil(early.recap?.previousTotalMinor, "120 days of history cover March")
        XCTAssertTrue(early.showsBanner)

        let later = try makeModel(now: date(2024, 5, 10), defaults: makeDefaults())
        XCTAssertNotNil(later.recap)
        XCTAssertFalse(later.showsBanner)
    }

    func testOpeningFromTheBannerPutsItAwayUntilNextMonth() throws {
        let defaults = makeDefaults()
        let model = try makeModel(now: date(2024, 5, 3), defaults: defaults)
        model.open(fromBanner: true)
        XCTAssertTrue(model.isShowingStory)
        XCTAssertFalse(model.showsBanner)
        XCTAssertEqual(defaults.string(forKey: MonthlyRecapModel.dismissedKey), "2024-04")
        model.reload()
        XCTAssertFalse(model.showsBanner, "Stays away after a reload")

        XCTAssertFalse(try makeModel(now: date(2024, 5, 4), defaults: defaults).showsBanner, "And after a relaunch")
        XCTAssertTrue(try makeModel(now: date(2024, 6, 2), defaults: defaults).showsBanner, "June brings May's recap")
    }

    func testClosingTheBannerKeepsTheRecapReachable() throws {
        let model = try makeModel(now: date(2024, 5, 3), defaults: makeDefaults())
        model.dismissBanner()
        XCTAssertFalse(model.showsBanner)
        XCTAssertFalse(model.isShowingStory)
        XCTAssertNotNil(model.recap)
        model.open()
        XCTAssertTrue(model.isShowingStory)
    }

    func testOpeningUsesTheBudgetsAsTheyAreNow() throws {
        let now = date(2024, 5, 10)
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply(SampleData.transactions(asOf: now, calendar: calendar), refreshedAccountIDs: [])
        let budgets = BudgetBox()
        let model = MonthlyRecapModel(repository: repository, budgets: { budgets.value }, defaults: makeDefaults(),
                                      source: .repository, now: { now }, calendar: calendar)
        model.reload()
        XCTAssertNotEqual(model.recap?.streak?.kind, .withinAllowance)

        // Budgets set in the editor: nothing reloads the recap until it is opened.
        budgets.value = [.groceries: 10_000_000]
        model.open()
        XCTAssertTrue(model.isShowingStory)
        XCTAssertEqual(model.recap?.streak?.kind, .withinAllowance)
    }

    func testNothingWithoutTransactions() throws {
        let model = try makeModel(now: date(2024, 5, 3), defaults: makeDefaults(), filled: false)
        XCTAssertNil(model.recap)
        XCTAssertFalse(model.showsBanner)
        model.open(fromBanner: true)
        XCTAssertFalse(model.isShowingStory)
    }

    func testUITestsSeeNoRecapUnlessTheyAskForIt() throws {
        XCTAssertEqual(MonthlyRecapModel.Source.from(arguments: ["app"]), .repository)
        XCTAssertEqual(MonthlyRecapModel.Source.from(arguments: ["app", "-UITestMockData"]), .off)
        XCTAssertEqual(MonthlyRecapModel.Source.from(arguments: ["app", "-UITestMockData", "-UITestRecap"]), .sample)
        XCTAssertEqual(MonthlyRecapModel.Source.from(arguments: ["app", "-UITestRecap"]), .repository)

        let off = try makeModel(now: date(2024, 5, 3), defaults: makeDefaults(), source: .off)
        XCTAssertNil(off.recap)
        XCTAssertFalse(off.showsBanner)

        // Sample source: sample transactions whatever the store holds, and the banner on any date.
        let sample = try makeModel(now: date(2024, 5, 20), defaults: makeDefaults(), source: .sample, filled: false)
        XCTAssertNotNil(sample.recap)
        XCTAssertTrue(sample.showsBanner)
        sample.dismissBanner()
        sample.reload()
        XCTAssertFalse(sample.showsBanner)
    }

    // MARK: Wording

    private var april: DateInterval { SpendingInsights.month(containing: date(2024, 4, 15), calendar: calendar) }

    func testSlidesFollowTheRecapsPages() {
        let recap = MonthlyRecap(
            month: april, totalMinor: 120_000, previousTotalMinor: 140_000,
            topCategory: CategorySpend(category: .groceries, amountMinor: 30_000),
            bestDay: DailySpend(day: calendar.startOfDay(for: date(2024, 4, 9)), amountMinor: 340), noSpendDays: 3,
            streak: .init(kind: .withinAllowance, days: 6),
            biggestChange: CategoryChange(category: .eatingOut, currentMinor: 9_000, previousMinor: 14_000))
        let text = MonthlyRecapText(recap: recap)
        let slides = text.slides
        XCTAssertEqual(slides.map(\.page), [.total, .topCategory, .bestDay, .streak, .biggestChange])

        XCTAssertEqual(slides[0].headline, "£1,200.00")
        XCTAssertEqual(slides[0].detail, "That's £200.00 less than in \(text.previousMonthName).")
        XCTAssertEqual(slides[0].tone, .positive)

        XCTAssertEqual(slides[1].headline, "Groceries")
        XCTAssertTrue(slides[1].detail.contains("£300.00"), slides[1].detail)
        XCTAssertTrue(slides[1].detail.contains("25"), slides[1].detail)

        XCTAssertTrue(slides[2].detail.contains("£3.40"), slides[2].detail)
        XCTAssertTrue(slides[2].detail.contains("3 days with no spending"), slides[2].detail)

        XCTAssertEqual(slides[3].headline, "6 days")
        XCTAssertEqual(slides[3].detail, "in a row within your daily allowance.")

        XCTAssertEqual(slides[4].headline, "Eating out")
        XCTAssertEqual(slides[4].detail, "£50.00 less than in \(text.previousMonthName): £90.00, down from £140.00.")
        XCTAssertEqual(slides[4].tone, .positive)
    }

    func testWordingForARiseAndForAMonthWithNothingToCompare() {
        let alone = MonthlyRecapText(recap: MonthlyRecap(month: april, totalMinor: 5_000))
        XCTAssertEqual(alone.slides.map(\.page), [.total])
        XCTAssertEqual(alone.slides[0].tone, .neutral)
        XCTAssertTrue(alone.slides[0].detail.contains("enough of \(alone.previousMonthName)"), alone.slides[0].detail)

        let rise = MonthlyRecapText(recap: MonthlyRecap(
            month: april, totalMinor: 150_000, previousTotalMinor: 140_000,
            streak: .init(kind: .noSpend, days: 2),
            biggestChange: CategoryChange(category: .travel, currentMinor: 8_000, previousMinor: 0)))
        XCTAssertEqual(rise.slides.map(\.page), [.total, .streak, .biggestChange])
        XCTAssertEqual(rise.slides[0].detail, "That's £100.00 more than in \(rise.previousMonthName).")
        XCTAssertEqual(rise.slides[0].tone, .warning)
        XCTAssertEqual(rise.slides[1].detail, "in a row with nothing spent.")
        XCTAssertEqual(rise.slides[2].detail, "£80.00 in \(rise.monthName), after nothing in \(rise.previousMonthName).")
        XCTAssertEqual(rise.slides[2].tone, .warning)
    }
}

/// Budgets that can change under a model, as the budget editor changes the settings.
@MainActor
private final class BudgetBox {
    var value: [SpendCategory: Int] = [:]
}
