import AppIntents
import Foundation
import SharedModels

// Savings goals and budgets as Shortcuts actions: "Add money to a goal", "Set a budget" and
// "How close am I to my goal?". They are actions only, with no Siri phrases of their own: an app
// can have at most 10 App Shortcuts and DayLedger has 10 (`DayLedgerShortcuts`).
//
// They run in the app (the system launches it in the background), through the same storage as
// the screens: goals through the cloud sync service's `GoalRepository`, so the change syncs; budgets
// through `AppSettings.categoryBudgets`. Goals marked as done (`CompletedGoals`) aren't offered.

/// "Add money to a goal": puts an amount aside for one of the goals still being saved for.
struct AddMoneyToGoalIntent: AppIntent {
    static var title: LocalizedStringResource { "Add money to a goal" }
    static var description: IntentDescription {
        IntentDescription("Puts money aside for one of your DayLedger savings goals.")
    }

    @Parameter(title: "Goal", requestValueDialog: "Which goal?")
    var goal: GoalEntity

    @Parameter(title: "Amount", description: "How much to put aside, in pounds.",
               requestValueDialog: "How much are you putting aside?")
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) to \(\.$goal)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let service = GoalBudgetIntents.current else {
            return .result(dialog: "\(GoalBudgetOutcome.notReady.text)")
        }
        return .result(dialog: "\(service.addMoney(amount, toGoalID: goal.id).text)")
    }
}

/// "Set a budget": sets (or, with 0, removes) the monthly budget for one category.
struct SetBudgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Set a budget" }
    static var description: IntentDescription {
        IntentDescription("Sets the monthly budget for a category in DayLedger. Set 0 to remove it.")
    }

    @Parameter(title: "Category", requestValueDialog: "Which category?")
    var category: BudgetCategoryOption

    @Parameter(title: "Amount", description: "The monthly budget, in pounds. 0 removes it.",
               requestValueDialog: "How much a month?")
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Set the \(\.$category) budget to \(\.$amount)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let service = GoalBudgetIntents.current else {
            return .result(dialog: "\(GoalBudgetOutcome.notReady.text)")
        }
        return .result(dialog: "\(service.setBudget(amount, for: category.spendCategory).text)")
    }
}

/// "How close am I to my goal?": what's saved, what's left and, with a date, what it takes a month.
/// Without a goal: the only goal being saved for, or all of them together.
struct GoalProgressIntent: AppIntent {
    static var title: LocalizedStringResource { "How close am I to my goal?" }
    static var description: IntentDescription {
        IntentDescription("Tells you how much you've saved for a goal and how much is left. Leave the goal empty for all of them.")
    }

    @Parameter(title: "Goal", description: "Leave empty for all your goals together.")
    var goal: GoalEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("How close am I to \(\.$goal)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Double> {
        guard let service = GoalBudgetIntents.current else {
            return .result(value: 0, dialog: "\(GoalBudgetOutcome.notReady.text)")
        }
        let answer = service.progress(goalID: goal?.id)
        return .result(value: Double(answer.remainingMinor) / 100, dialog: "\(answer.text)")
    }
}

// MARK: - The goal entity

/// A savings goal, for Shortcuts. Only goals still being saved for are suggested; a goal saved in a
/// shortcut that has since been marked as done or deleted still resolves by id (when it exists),
/// and the action then says why it can't add to it.
struct GoalEntity: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Savings goal" }
    static let defaultQuery = GoalEntityQuery()

    let id: String
    let name: String
    let detail: String

    init(_ goal: SavingsGoal) {
        id = goal.id
        name = goal.name
        let saved = MoneyFormatting.string(minorUnits: goal.savedMinor)
        let target = MoneyFormatting.string(minorUnits: goal.targetMinor)
        detail = String(localized: "\(saved) of \(target)")
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)", image: .init(systemName: "target"))
    }
}

struct GoalEntityQuery: EntityStringQuery {
    func entities(for identifiers: [GoalEntity.ID]) async throws -> [GoalEntity] {
        let all = await GoalBudgetIntents.allGoals()
        return identifiers.compactMap { id in all.first { $0.id == id }.map(GoalEntity.init) }
    }

    func entities(matching string: String) async throws -> [GoalEntity] {
        let open = await GoalBudgetIntents.openGoals()
        return CategoryOptions.matching(string, in: open, name: \.name).map(GoalEntity.init)
    }

    func suggestedEntities() async throws -> [GoalEntity] {
        await GoalBudgetIntents.openGoals().map(GoalEntity.init)
    }
}

// MARK: - What the actions do

/// What came of adding money or setting a budget, and what Siri says about it.
enum GoalBudgetOutcome: Equatable {
    case moneyAdded(SavingsGoal, amountMinor: Int)
    case budgetSet(SpendCategory, amountMinor: Int)
    case budgetRemoved(SpendCategory)
    /// Not a positive amount (0 for a budget), or more than DayLedger takes.
    case invalidAmount
    case goalNotFound
    /// Marked as done: it's no longer saved for.
    case goalDone(SavingsGoal)
    /// Income, transfers or a deleted category.
    case notBudgetable
    /// The store refused the save.
    case failed
    /// The app hasn't set itself up yet (it shouldn't happen: the system launches the app first).
    case notReady

    var text: String {
        switch self {
        case .moneyAdded(let goal, let amountMinor):
            let amount = MoneyFormatting.string(minorUnits: amountMinor)
            if goal.isReached {
                let saved = MoneyFormatting.string(minorUnits: goal.savedMinor)
                return String(localized: "Added \(amount) to \(goal.name). You've reached it: \(saved) saved.")
            }
            let left = MoneyFormatting.string(minorUnits: goal.remainingMinor)
            return String(localized: "Added \(amount) to \(goal.name). \(left) to go.")
        case .budgetSet(let category, let amountMinor):
            let amount = MoneyFormatting.string(minorUnits: amountMinor)
            return String(localized: "Your \(category.displayName) budget is now \(amount) a month.")
        case .budgetRemoved(let category):
            return String(localized: "Removed your \(category.displayName) budget.")
        case .invalidAmount:
            return String(localized: "That amount doesn't look right. Try an amount in pounds, like 25.")
        case .goalNotFound:
            return String(localized: "DayLedger couldn't find that goal. It may have been deleted.")
        case .goalDone(let goal):
            return String(localized: "\(goal.name) is marked as done. Move it back in DayLedger to keep saving for it.")
        case .notBudgetable:
            return String(localized: "That category can't have a budget.")
        case .failed:
            return String(localized: "DayLedger couldn't save that. Try again in the app.")
        case .notReady:
            return String(localized: "Open DayLedger once, then try again.")
        }
    }
}

/// The answer to "How close am I to my goal?".
struct GoalProgressAnswer: Equatable {
    /// Still to save (0 when reached or without goals).
    let remainingMinor: Int
    let text: String

    /// - Parameters:
    ///   - goal: The goal asked about. Nil: the only goal being saved for, or all of them together.
    ///   - overview: The goals, with done goals left out (`GoalsOverview(_:completed:)`).
    init(goal: SavingsGoal?, overview: GoalsOverview, now: Date = Date(), calendar: Calendar = .current) {
        let chosen = goal ?? (overview.goals.count == 1 ? overview.goals.first : nil)
        if let chosen {
            self.init(chosen, now: now, calendar: calendar)
            return
        }
        guard !overview.goals.isEmpty else {
            self.init(remainingMinor: 0,
                      text: String(localized: "You have no goals you're saving for. Add one from Insights in DayLedger."))
            return
        }
        let saved = MoneyFormatting.string(minorUnits: overview.savedMinor)
        let target = MoneyFormatting.string(minorUnits: overview.targetMinor)
        let percent = Int((overview.fraction * 100).rounded(.down))
        let count = overview.goals.count
        let text: String
        if overview.remainingMinor == 0 {
            text = String(localized: "You've reached all \(count) goals: \(saved) saved.")
        } else {
            let left = MoneyFormatting.string(minorUnits: overview.remainingMinor)
            text = String(localized: "Across your \(count) goals you've saved \(saved) of \(target) (\(percent)%). \(left) to go.")
        }
        self.init(remainingMinor: overview.remainingMinor, text: text)
    }

    init(remainingMinor: Int, text: String) {
        self.remainingMinor = remainingMinor
        self.text = text
    }

    private init(_ goal: SavingsGoal, now: Date, calendar: Calendar) {
        remainingMinor = goal.remainingMinor
        let saved = MoneyFormatting.string(minorUnits: goal.savedMinor)
        let target = MoneyFormatting.string(minorUnits: goal.targetMinor)
        guard !goal.isReached else {
            text = String(localized: "You've reached \(goal.name): \(saved) saved of \(target).")
            return
        }
        let percent = Int((goal.fraction * 100).rounded(.down))
        let left = MoneyFormatting.string(minorUnits: goal.remainingMinor)
        var sentence = String(localized: "\(goal.name): \(saved) of \(target) saved (\(percent)%). \(left) to go.")
        if goal.isOverdue(now: now, calendar: calendar) {
            sentence += " " + String(localized: "Its date has passed.")
        } else if let monthly = goal.monthlyAmountNeededMinor(now: now, calendar: calendar), monthly > 0,
                  let date = goal.targetDate {
            let amount = MoneyFormatting.string(minorUnits: monthly)
            let day = date.formatted(.dateTime.day().month(.wide).year())
            sentence += " " + String(localized: "\(amount) a month gets you there by \(day).")
        }
        text = sentence
    }
}

/// Does what the goal and budget actions ask, with the app's storage. Set up with the app's
/// environment (`start(in:)`), like `ManualPaymentIntents`.
@MainActor
final class GoalBudgetIntents {
    static var current: GoalBudgetIntents?

    private let goals: GoalRepository
    private let defaults: UserDefaults
    private let budgets: () -> [SpendCategory: Int]
    private let setBudgets: ([SpendCategory: Int]) -> Void
    private let onGoalsChange: () -> Void
    private let onBudgetsChange: () -> Void
    private let now: () -> Date

    /// - Parameters:
    ///   - defaults: Where the done marks are kept (`environment.defaults` in the app).
    ///   - budgets: The monthly budgets as they are now; `setBudgets` replaces them.
    init(goals: GoalRepository, defaults: UserDefaults,
         budgets: @escaping () -> [SpendCategory: Int], setBudgets: @escaping ([SpendCategory: Int]) -> Void,
         now: @escaping () -> Date = { Date() },
         onGoalsChange: @escaping () -> Void = {}, onBudgetsChange: @escaping () -> Void = {}) {
        self.goals = goals
        self.defaults = defaults
        self.budgets = budgets
        self.setBudgets = setBudgets
        self.now = now
        self.onGoalsChange = onGoalsChange
        self.onBudgetsChange = onBudgetsChange
    }

    static func start(in environment: AppEnvironment) {
        let settings = environment.settings
        let coordinator = environment.coordinator
        let widgets = environment.widgetPublisher
        current = GoalBudgetIntents(
            goals: environment.cloudSync.goals,
            defaults: environment.defaults,
            budgets: { settings.categoryBudgets },
            setBudgets: { settings.categoryBudgets = $0 },
            onGoalsChange: {
                // The screens reload (as after the weekly review), and the goal goes to the account.
                WeeklyReviewLauncher.shared.noteSavedChanges()
                coordinator.schedule(.cloud)
                widgets.publishGoals() // The savings goal widget.
            },
            onBudgetsChange: {
                WeeklyReviewLauncher.shared.noteSavedChanges()
                coordinator.schedule(.widget) // Budget left on the widget and in Siri's answers.
            }
        )
    }

    /// Every goal, being saved for or done. Empty before the app has set itself up.
    static func allGoals() -> [SavingsGoal] {
        current?.goals.goals() ?? []
    }

    /// The goals still being saved for, in the order the goals list shows them.
    static func openGoals() -> [SavingsGoal] {
        current?.overview.goals ?? []
    }

    /// The goals with the done ones apart.
    var overview: GoalsOverview {
        GoalsOverview(goals.goals(), completed: CompletedGoals(defaults: defaults), now: now())
    }

    /// Puts `amount` pounds aside for the goal.
    func addMoney(_ amount: Double, toGoalID id: String) -> GoalBudgetOutcome {
        guard let amountMinor = Self.minorUnits(amount), amountMinor > 0 else { return .invalidAmount }
        // Read the stored goal: a sync may have changed it since the shortcut was made.
        guard let goal = goals.goal(id: id) else { return .goalNotFound }
        if CompletedGoals(defaults: defaults).isDone(goal) { return .goalDone(goal) }
        let after = goal.adding(amountMinor)
        do {
            try goals.save(after, now: now())
        } catch {
            return .failed
        }
        onGoalsChange()
        return .moneyAdded(after, amountMinor: amountMinor)
    }

    /// Sets the category's monthly budget to `amount` pounds; 0 removes it.
    func setBudget(_ amount: Double, for category: SpendCategory) -> GoalBudgetOutcome {
        guard BudgetCalculator.budgetableCategories.contains(category) else { return .notBudgetable }
        guard let amountMinor = Self.minorUnits(amount) else { return .invalidAmount }
        var limits = budgets()
        if amountMinor == 0 {
            limits[category] = nil
            // As the budget editor does: no budget, nothing to carry over.
            BudgetRollover.setEnabled(false, for: category)
        } else {
            limits[category] = amountMinor
        }
        setBudgets(limits)
        onBudgetsChange()
        return amountMinor == 0 ? .budgetRemoved(category) : .budgetSet(category, amountMinor: amountMinor)
    }

    /// How close the goal is. Nil: the only goal being saved for, or all of them together.
    func progress(goalID: String?) -> GoalProgressAnswer {
        let overview = self.overview
        guard let goalID else { return GoalProgressAnswer(goal: nil, overview: overview, now: now()) }
        guard let goal = overview.goals.first(where: { $0.id == goalID })
                ?? overview.completed.first(where: { $0.id == goalID })?.goal else {
            return GoalProgressAnswer(remainingMinor: 0, text: GoalBudgetOutcome.goalNotFound.text)
        }
        return GoalProgressAnswer(goal: goal, overview: overview, now: now())
    }

    /// Pounds to pence. Nil when negative, not a number, or more than DayLedger takes.
    static func minorUnits(_ amount: Double) -> Int? {
        guard amount.isFinite, amount >= 0, amount <= Double(GoalAmount.maximumMinor) / 100 else { return nil }
        return MoneyFormatting.minorUnits(fromMajor: amount)
    }
}
