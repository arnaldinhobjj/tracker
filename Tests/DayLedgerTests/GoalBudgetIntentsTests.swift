import SharedModels
import XCTest
@testable import DayLedger

/// The Shortcuts actions for goals and budgets ("Add money to a goal", "Set a budget", "How close
/// am I to my goal?"), and done goals left out of the weekly review and the "Add to a goal" quick action.
@MainActor
final class GoalBudgetIntentsTests: XCTestCase {
    // Keep the container alive for the whole test.
    private lazy var container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
    private lazy var repository = GoalRepository(container: container)
    private let suiteName = "GoalBudgetIntentsTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private let now = Date(timeIntervalSince1970: 1_797_336_000) // 15 Dec 2026
    private var budgets: [SpendCategory: Int] = [:]
    private var goalChanges = 0
    private var budgetChanges = 0

    override func tearDown() async throws {
        BudgetRollover.register(defaults: UserDefaults(suiteName: "GoalBudgetIntentsTests.none")!)
        UserDefaults().removePersistentDomain(forName: suiteName)
        UserDefaults().removePersistentDomain(forName: "GoalBudgetIntentsTests.none")
    }

    private func makeService() -> GoalBudgetIntents {
        GoalBudgetIntents(goals: repository, defaults: defaults,
                          budgets: { [unowned self] in budgets },
                          setBudgets: { [unowned self] in budgets = $0 },
                          now: { [unowned self] in now },
                          onGoalsChange: { [unowned self] in goalChanges += 1 },
                          onBudgetsChange: { [unowned self] in budgetChanges += 1 })
    }

    private func markDone(_ goal: SavingsGoal) {
        var marks = CompletedGoals(defaults: defaults)
        XCTAssertTrue(marks.markDone(goal, at: now))
        marks.save(to: defaults)
    }

    // MARK: Add money to a goal

    func testMoneyIsAddedToTheStoredGoalAndSynced() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 10_000))
        let outcome = makeService().addMoney(25.5, toGoalID: "g1")

        let saved = try XCTUnwrap(repository.goal(id: "g1"))
        XCTAssertEqual(saved.savedMinor, 12_550)
        XCTAssertEqual(outcome, .moneyAdded(saved, amountMinor: 2_550))
        XCTAssertEqual(outcome.text, "Added £25.50 to Bike. £374.50 to go.")
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["g1"], "Uploaded at the next sync")
        XCTAssertEqual(goalChanges, 1)
    }

    func testReachingTheTargetSaysSo() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 45_000))
        let outcome = makeService().addMoney(50, toGoalID: "g1")
        XCTAssertEqual(outcome.text, "Added £50.00 to Bike. You've reached it: £500.00 saved.")
    }

    func testBadAmountsMissingAndDoneGoalsChangeNothing() throws {
        let done = SavingsGoal(id: "done", name: "Laptop", targetMinor: 10_000, savedMinor: 10_000)
        try repository.save(done)
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 0))
        markDone(done)
        let service = makeService()

        XCTAssertEqual(service.addMoney(0, toGoalID: "g1"), .invalidAmount)
        XCTAssertEqual(service.addMoney(-5, toGoalID: "g1"), .invalidAmount)
        XCTAssertEqual(service.addMoney(.nan, toGoalID: "g1"), .invalidAmount)
        XCTAssertEqual(service.addMoney(2_000_000_000, toGoalID: "g1"), .invalidAmount)
        XCTAssertEqual(service.addMoney(5, toGoalID: "gone"), .goalNotFound)
        XCTAssertEqual(service.addMoney(5, toGoalID: "done"), .goalDone(done))
        XCTAssertEqual(repository.goal(id: "g1")?.savedMinor, 0)
        XCTAssertEqual(repository.goal(id: "done")?.savedMinor, 10_000)
        XCTAssertEqual(goalChanges, 0)
    }

    // MARK: The goal list Shortcuts offers

    func testDoneGoalsAreNotOffered() throws {
        let done = SavingsGoal(id: "done", name: "Laptop", targetMinor: 10_000, savedMinor: 10_000)
        try repository.save(done)
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 0))
        markDone(done)
        let service = makeService()

        XCTAssertEqual(service.overview.goals.map(\.id), ["g1"])
        XCTAssertEqual(service.overview.completed.map(\.id), ["done"])
    }

    func testTheGoalEntityShowsSavedOfTarget() {
        let entity = GoalEntity(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 12_550))
        XCTAssertEqual(entity.id, "g1")
        XCTAssertEqual(entity.name, "Bike")
        XCTAssertEqual(entity.detail, "£125.50 of £500.00")
    }

    // MARK: Set a budget

    func testABudgetIsSetAndChanged() {
        budgets = [.groceries: 30_000]
        let service = makeService()

        XCTAssertEqual(service.setBudget(150, for: .eatingOut), .budgetSet(.eatingOut, amountMinor: 15_000))
        XCTAssertEqual(service.setBudget(320.25, for: .groceries), .budgetSet(.groceries, amountMinor: 32_025))
        XCTAssertEqual(budgets, [.groceries: 32_025, .eatingOut: 15_000])
        XCTAssertEqual(budgetChanges, 2)
        XCTAssertEqual(GoalBudgetOutcome.budgetSet(.groceries, amountMinor: 32_025).text,
                       "Your \(SpendCategory.groceries.displayName) budget is now £320.25 a month.")
    }

    func testZeroRemovesTheBudgetAndItsRollover() {
        BudgetRollover.register(defaults: defaults)
        BudgetRollover.setEnabled(true, for: .groceries)
        budgets = [.groceries: 30_000, .eatingOut: 15_000]

        XCTAssertEqual(makeService().setBudget(0, for: .groceries), .budgetRemoved(.groceries))
        XCTAssertEqual(budgets, [.eatingOut: 15_000])
        XCTAssertFalse(BudgetRollover.isEnabled(for: .groceries), "Nothing to carry over without a budget")
    }

    func testABudgetForACustomCategoryCanBeSet() {
        let custom = CustomCategory(id: "custom-climbing", name: "Climbing", symbolName: "figure.climbing", colorHex: 0x30A46C)
        CustomCategories.replace(with: [custom])
        defer { CustomCategories.replace(with: []) }

        XCTAssertEqual(makeService().setBudget(40, for: custom.category), .budgetSet(custom.category, amountMinor: 4_000))
        XCTAssertEqual(budgets, [custom.category: 4_000])
    }

    func testIncomeAndBadAmountsAreRefused() {
        let service = makeService()
        XCTAssertEqual(service.setBudget(100, for: .income), .notBudgetable)
        XCTAssertEqual(service.setBudget(-1, for: .groceries), .invalidAmount)
        XCTAssertEqual(service.setBudget(.infinity, for: .groceries), .invalidAmount)
        XCTAssertTrue(budgets.isEmpty)
        XCTAssertEqual(budgetChanges, 0)
    }

    // MARK: How close am I to my goal?

    func testOneGoalsProgress() throws {
        let date = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: 6, to: now))
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000, targetDate: date))
        let answer = makeService().progress(goalID: "g1")

        XCTAssertEqual(answer.remainingMinor, 90_000)
        XCTAssertTrue(answer.text.hasPrefix("Holiday: £300.00 of £1,200.00 saved (25%). £900.00 to go."), answer.text)
        XCTAssertTrue(answer.text.contains("£150.00 a month gets you there by"), answer.text)
    }

    func testWithoutAGoalTheOnlyOneOrAllTogether() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 10_000))
        let service = makeService()
        XCTAssertEqual(service.progress(goalID: nil).text, "Bike: £100.00 of £500.00 saved (20%). £400.00 to go.")

        try repository.save(SavingsGoal(id: "g2", name: "Car", targetMinor: 50_000, savedMinor: 40_000))
        let together = service.progress(goalID: nil)
        XCTAssertEqual(together.remainingMinor, 50_000)
        XCTAssertEqual(together.text, "Across your 2 goals you've saved £500.00 of £1,000.00 (50%). £500.00 to go.")
    }

    func testDoneGoalsAreLeftOutOfTheTotalButCanStillBeAskedAbout() throws {
        let done = SavingsGoal(id: "done", name: "Laptop", targetMinor: 10_000, savedMinor: 10_000)
        try repository.save(done)
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 10_000))
        markDone(done)
        let service = makeService()

        XCTAssertTrue(service.progress(goalID: nil).text.hasPrefix("Bike:"), "The only goal being saved for")
        XCTAssertEqual(service.progress(goalID: "done").text, "You've reached Laptop: £100.00 saved of £100.00.")
        XCTAssertEqual(service.progress(goalID: "gone").text, GoalBudgetOutcome.goalNotFound.text)
    }

    func testWithoutGoals() {
        let answer = makeService().progress(goalID: nil)
        XCTAssertEqual(answer.remainingMinor, 0)
        XCTAssertEqual(answer.text, "You have no goals you're saving for. Add one from Insights in DayLedger.")
    }

    // MARK: Done goals elsewhere

    func testTheWeeklyReviewLeavesDoneGoalsOut() throws {
        let done = SavingsGoal(id: "done", name: "Laptop", targetMinor: 10_000, savedMinor: 10_000)
        let open = SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 0)
        let reachedNotDone = SavingsGoal(id: "g2", name: "Car", targetMinor: 5_000, savedMinor: 5_000)
        markDone(done)

        let shown = WeeklyReviewModel.goalsBeingSavedFor([done, open, reachedNotDone], completed: CompletedGoals(defaults: defaults))
        XCTAssertEqual(shown.map(\.id), ["g1", "g2"])
    }

    func testTheAddToAGoalQuickActionLeavesDoneGoalsOut() throws {
        let done = SavingsGoal(id: "done", name: "Laptop", targetMinor: 10_000, savedMinor: 10_000)
        try repository.save(done)
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 0))
        markDone(done)

        // The quick action lists `GoalsModel.overview.goals`: only the goal being saved for is left,
        // so it goes straight to adding money to it.
        let model = GoalsModel(repository: repository, defaults: defaults, now: { [now] in now }, feedback: { _ in })
        XCTAssertEqual(AddToGoalStep(goals: model.overview.goals), .addMoney(goalID: "g1"))
    }
}
