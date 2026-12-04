import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class InsightsViewModelTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true, isPending: false)
    }

    private func makeModel(now: Date) throws -> (InsightsViewModel, AppSettings) {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        try repository.apply([
            tx("feb1", 3_000, date(2, 2), .groceries),
            tx("feb2", 5_000, date(2, 20), .shopping),
            tx("mar1", 1_000, date(3, 1), .groceries),
            tx("mar2", 2_500, date(3, 3), .eatingOut),
            tx("mar3", 400, date(3, 4, 8), .coffee),
        ], refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { now })
        model.reload()
        return (model, settings)
    }

    func testThisMonthSoFarComparedWithTheSameDaysLastMonth() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertTrue(model.isCurrentMonth)
        XCTAssertFalse(model.canGoForward)
        XCTAssertEqual(model.totalMinor, 3_900)
        XCTAssertEqual(model.previousTotalMinor, 3_000, "1–4 February only, not the shopping on the 20th")
        XCTAssertEqual(model.changeFromPrevious ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertEqual(model.byCategory.map(\.category), [.eatingOut, .groceries, .coffee])
        XCTAssertEqual(model.daily.count, 4)
    }

    func testNoSpendDaysCountFinishedDaysSinceTheFirstTransaction() throws {
        let (model, _) = try makeModel(now: date(3, 8, 18))
        XCTAssertEqual(model.noSpendDays, NoSpendDays(count: 4, streak: 3), "2, 5, 6 and 7 March; today isn't over")

        model.showPreviousMonth()
        XCTAssertEqual(model.noSpendDays, NoSpendDays(count: 26, streak: 9),
                       "From 2 February (the first transaction): 28 days, spending on two")
    }

    func testProjectionOnlyForTheCurrentMonthAfterTheFirstWeek() throws {
        let (early, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertNil(early.projectedTotalMinor, "First week of March")

        let (model, _) = try makeModel(now: date(3, 8, 18))
        let projected = try XCTUnwrap(model.projectedTotalMinor)
        XCTAssertGreaterThan(projected, model.totalMinor, "More of March to come")
        model.showPreviousMonth()
        XCTAssertNil(model.projectedTotalMinor, "February is over")
    }

    func testPastMonthsCompareWholeMonths() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        model.showPreviousMonth()
        XCTAssertFalse(model.isCurrentMonth)
        XCTAssertTrue(model.canGoForward)
        XCTAssertEqual(model.totalMinor, 8_000)
        XCTAssertEqual(model.previousTotalMinor, 0)
        XCTAssertNil(model.changeFromPrevious, "Nothing in January to compare with")
        XCTAssertEqual(model.daily.count, 29)

        model.showNextMonth()
        XCTAssertTrue(model.isCurrentMonth)
        model.showNextMonth()
        XCTAssertTrue(model.isCurrentMonth, "Never past this month")
    }

    func testSixMonthTrendAveragesFinishedMonths() throws {
        let (model, _) = try makeModel(now: date(3, 4, 18))
        XCTAssertEqual(model.trend.count, 6)
        XCTAssertEqual(model.trend.first?.month, calendar.date(from: DateComponents(year: 2023, month: 10, day: 1)),
                       "October to March")
        XCTAssertEqual(model.trend.suffix(2).map(\.amountMinor), [8_000, 3_900])
        XCTAssertEqual(model.trendAverageMinor, 8_000, "March is still going, so only February counts")

        model.showPreviousMonth()
        XCTAssertEqual(model.trend.last?.amountMinor, 8_000, "Ends with the month shown")
        XCTAssertEqual(model.trendAverageMinor, 8_000)
    }

    func testBudgetsAreSavedOnThisDeviceAndTracked() throws {
        let (model, settings) = try makeModel(now: date(3, 4, 18))
        model.setBudgets([.eatingOut: 2_000, .groceries: 10_000, .coffee: 0])
        XCTAssertEqual(settings.categoryBudgets, [.eatingOut: 2_000, .groceries: 10_000])
        XCTAssertEqual(model.budgets.map(\.category), [.eatingOut, .groceries])
        XCTAssertEqual(model.budgets.first?.level, .over)
        XCTAssertEqual(model.budgets.first?.remainingMinor, -500)

        // Kept across launches, and not part of the synced (unencrypted) account settings.
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        let first = AppSettings(defaults: defaults)
        let changedAt = first.changedAt
        first.categoryBudgets = [.travel: 50_000]
        XCTAssertEqual(AppSettings(defaults: defaults).categoryBudgets, [.travel: 50_000])
        XCTAssertEqual(first.changedAt, changedAt, "Budgets don't count as a synced settings change")

        first.resetToDefaults()
        XCTAssertTrue(AppSettings(defaults: defaults).categoryBudgets.isEmpty, "Deleting all data removes budgets")
    }

    func testRegularPaymentsAreFoundInHistory() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        try repository.apply([
            tx("g1", 2_499, date(1, 1), .health), tx("g2", 2_499, date(2, 1), .health), tx("g3", 2_499, date(3, 1), .health),
        ].map { var gym = $0; gym.merchant = "PureGym"; return gym }, refreshedAccountIDs: [])
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let model = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 10) })
        model.reload()
        XCTAssertEqual(model.recurring.map(\.merchant), ["PureGym"])
        XCTAssertEqual(model.recurringMonthlyTotalMinor, 2_499)
    }

    func testBudgetAmountsShowAsTyped() {
        XCTAssertEqual(BudgetEditorView.text(for: 15_000), "150")
        XCTAssertEqual(BudgetEditorView.text(for: 1_250), "12.50")
        XCTAssertEqual(BudgetEditorView.text(for: 5), "0.05")
    }
}
