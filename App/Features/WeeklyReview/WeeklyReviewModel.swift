import Foundation
import Observation
import SharedModels

/// The weekly review's data and where the user is in it: the week's payments still in "Other"
/// (which can be sorted on the spot), this month's budgets that are close to their limit, and the
/// savings goals. Worked out on this iPhone from its own data.
@MainActor
@Observable
final class WeeklyReviewModel: Identifiable {
    /// The week's payments that were in "Other" when the review opened. One that is sorted stays
    /// in the list, showing its new category, so a slip can be put right.
    private(set) var payments: [BankTransaction]
    /// All the week's payments in "Other" when the review opened, including those not listed.
    private(set) var otherPaymentCount: Int
    /// Budgets at 80% or more this month, those over first.
    private(set) var budgets: [BudgetStatus] = []
    /// How many budgets are set.
    private(set) var budgetCount = 0
    private(set) var goals: [SavingsGoal] = []
    private(set) var progress = WeeklyReviewProgress()
    var error: UserFacingError?

    /// The seven days the review covers.
    let week: DateInterval

    private let repository: TransactionRepository
    private let currentBudgets: @MainActor () -> [SpendCategory: Int]
    private let currentGoals: @MainActor () -> [SavingsGoal]
    private let onChange: @MainActor () -> Void
    private let calendar: Calendar
    private let now: Date
    private var hasChanges = false

    /// - Parameters:
    ///   - budgets: The monthly budgets as they are now.
    ///   - goals: The savings goals being saved for now (done goals left out).
    ///   - onChange: Runs once, when the review closes, if a payment's category was changed.
    init(repository: TransactionRepository, budgets: @escaping @MainActor () -> [SpendCategory: Int],
         goals: @escaping @MainActor () -> [SavingsGoal], now: Date = Date(), calendar: Calendar = .current,
         onChange: @escaping @MainActor () -> Void = {}) {
        self.repository = repository
        currentBudgets = budgets
        currentGoals = goals
        self.onChange = onChange
        self.calendar = calendar
        self.now = now
        let week = WeeklyReview.week(endingOn: now, calendar: calendar)
        self.week = week
        let review = WeeklyReview.make(weekTransactions: repository.transactions(from: week.start, to: week.end),
                                       budgetStatuses: [], goals: [], now: now, calendar: calendar)
        payments = review.otherPayments
        otherPaymentCount = review.otherPaymentCount
        reloadBudgetsAndGoals()
    }

    convenience init(environment: AppEnvironment) {
        self.init(repository: environment.transactionRepository,
                  budgets: { [settings = environment.settings] in settings.categoryBudgets },
                  // Goals marked as done aren't being saved for, so the review leaves them out.
                  goals: { [goals = environment.cloudSync.goals, defaults = environment.defaults] in
                      WeeklyReviewModel.goalsBeingSavedFor(goals.goals(), completed: CompletedGoals(defaults: defaults))
                  },
                  onChange: { [coordinator = environment.coordinator] in
                      // Categories affect the widget, which visits a payment is matched to, and the account.
                      coordinator.schedule([.widget, .calendar, .cloud])
                      // And the screens under the sheet show the categories as they are now.
                      WeeklyReviewLauncher.shared.noteSavedChanges()
                  })
    }

    /// The goals the review shows: every goal but those marked as done.
    nonisolated static func goalsBeingSavedFor(_ goals: [SavingsGoal], completed: CompletedGoals) -> [SavingsGoal] {
        goals.filter { !completed.isDone($0) }
    }

    /// The categories a payment in "Other" can be moved to.
    /// Worked out each time, as the user's own categories can be added and deleted.
    static var categories: [SpendCategory] { SpendCategory.allCases.filter { $0 != .other } }

    /// Payments in the list that are still in "Other".
    var paymentsLeftInOther: Int {
        payments.filter { $0.category == .other }.count
    }

    /// Payments in "Other" this week that the list has no room for.
    var paymentsNotListed: Int {
        max(0, otherPaymentCount - payments.count)
    }

    /// Moves one of the listed payments to the category. The choice is kept when the bank
    /// updates the transaction, like one made on the transaction's page.
    func setCategory(_ category: SpendCategory, for payment: BankTransaction) {
        do {
            try repository.setUserCategory(category, forTransactionIDs: [payment.id])
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't change the category"),
                                         message: error.localizedDescription, action: .none)
            return
        }
        hasChanges = true
        if let index = payments.firstIndex(where: { $0.id == payment.id }), let updated = repository.transaction(id: payment.id) {
            payments[index] = updated
        }
        // A payment that left "Other" can push a budget towards its limit.
        reloadBudgetsAndGoals()
    }

    func next() {
        progress.next()
    }

    func skip() {
        progress.skip()
    }

    func back() {
        progress.back()
    }

    /// The review closed (finished, or put away part-way): pass on any category changes.
    func close() {
        guard hasChanges else { return }
        hasChanges = false
        onChange()
    }

    private func reloadBudgetsAndGoals() {
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        let spending = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
        let limits = currentBudgets()
        let rollover = BudgetRollover.carries(budgets: limits, into: month, calendar: calendar) { repository.transactions(from: $0, to: $1) }
        let review = WeeklyReview.make(weekTransactions: [],
                                       budgetStatuses: BudgetCalculator.statuses(budgets: limits, spending: spending, rollover: rollover),
                                       goals: currentGoals(), now: now, calendar: calendar)
        budgets = review.budgets
        budgetCount = review.budgetCount
        goals = review.goals
    }
}
