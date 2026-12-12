import Foundation

/// The three things the weekly review looks at, in the order they are shown.
public enum WeeklyReviewStep: Int, CaseIterable, Sendable, Hashable {
    /// Payments still in the "Other" category.
    case otherPayments
    /// Budgets that are close to their limit, or over it.
    case budgets
    /// Savings goals.
    case goals
}

/// What the weekly review shows: the week's payments still in "Other", this month's budgets
/// that are close to their limit or over it, and the savings goals.
public struct WeeklyReview: Equatable, Sendable {
    /// The most payments listed on the first step; `otherPaymentCount` says how many there are.
    public static let otherPaymentLimit = 20

    /// The seven days the review covers.
    public var week: DateInterval
    /// Payments in "Other" this week, largest first (at most `otherPaymentLimit`).
    public var otherPayments: [BankTransaction]
    /// All the week's payments in "Other", including those not listed.
    public var otherPaymentCount: Int
    /// Budgets at 80% or more this month, those over their limit first.
    public var budgets: [BudgetStatus]
    /// How many budgets are set, whatever their level.
    public var budgetCount: Int
    /// Savings goals: overdue first, then by target date, then those without one; reached last.
    public var goals: [SavingsGoal]

    public init(week: DateInterval, otherPayments: [BankTransaction], otherPaymentCount: Int, budgets: [BudgetStatus],
                budgetCount: Int, goals: [SavingsGoal]) {
        self.week = week
        self.otherPayments = otherPayments
        self.otherPaymentCount = otherPaymentCount
        self.budgets = budgets
        self.budgetCount = budgetCount
        self.goals = goals
    }

    /// The review for the seven days that end today.
    /// - Parameters:
    ///   - weekTransactions: The transactions in `week(endingOn:)`.
    ///   - budgetStatuses: This month's budgets (`BudgetCalculator.statuses`).
    public static func make(weekTransactions: [BankTransaction], budgetStatuses: [BudgetStatus], goals: [SavingsGoal],
                            now: Date, calendar: Calendar = .current) -> WeeklyReview {
        let other = otherPayments(weekTransactions)
        return WeeklyReview(week: week(endingOn: now, calendar: calendar),
                            otherPayments: Array(other.prefix(otherPaymentLimit)),
                            otherPaymentCount: other.count,
                            budgets: budgetsNearLimit(budgetStatuses),
                            budgetCount: budgetStatuses.count,
                            goals: goalsInOrder(goals, now: now, calendar: calendar))
    }

    /// The seven days that end with `day`: from the start of the day six days before it to the
    /// start of the day after it.
    public static func week(endingOn day: Date, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: day)
        let start = calendar.date(byAdding: .day, value: -6, to: today) ?? today.addingTimeInterval(-6 * 86_400)
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return DateInterval(start: start, end: max(start, end))
    }

    /// Payments still in "Other" that count towards spending, largest first (the newest first
    /// among equal amounts). Money in, and payments left out of spending, aren't listed: sorting
    /// them wouldn't change any figure.
    public static func otherPayments(_ transactions: [BankTransaction]) -> [BankTransaction] {
        transactions
            .filter { $0.category == .other && $0.direction == .debit && !$0.isExcludedFromSpending }
            .sorted { ($1.amountMinor, $1.timestamp, $0.id) < ($0.amountMinor, $0.timestamp, $1.id) }
    }

    /// Budgets at 80% or more of their limit: those over first, then the fullest first.
    public static func budgetsNearLimit(_ statuses: [BudgetStatus]) -> [BudgetStatus] {
        statuses
            .filter { $0.level != .onTrack }
            .sorted { first, second in
                let firstOver = first.level == .over
                let secondOver = second.level == .over
                if firstOver != secondOver { return firstOver }
                if first.fraction != second.fraction { return first.fraction > second.fraction }
                return first.category.rawValue < second.category.rawValue
            }
    }

    /// Goals in the order they need attention: overdue ones, then those with a target date
    /// (soonest first), then those without, then the ones already reached. By name within each.
    public static func goalsInOrder(_ goals: [SavingsGoal], now: Date, calendar: Calendar = .current) -> [SavingsGoal] {
        func rank(_ goal: SavingsGoal) -> Int {
            if goal.isReached { return 3 }
            if goal.isOverdue(now: now, calendar: calendar) { return 0 }
            return goal.targetDate == nil ? 2 : 1
        }
        return goals.sorted { first, second in
            let firstRank = rank(first)
            let secondRank = rank(second)
            if firstRank != secondRank { return firstRank < secondRank }
            if let firstDate = first.targetDate, let secondDate = second.targetDate, firstDate != secondDate {
                return firstDate < secondDate
            }
            return (first.name, first.id) < (second.name, second.id)
        }
    }

    /// True when a step has nothing that needs a look, so its screen says so instead of listing.
    public func isClear(_ step: WeeklyReviewStep) -> Bool {
        switch step {
        case .otherPayments: return otherPayments.isEmpty
        case .budgets: return budgets.isEmpty
        case .goals: return goals.isEmpty
        }
    }
}

/// Where the user is in the weekly review. Each step is left with Next or with Skip; either way
/// the next one follows, and the review is finished after the last.
public struct WeeklyReviewProgress: Equatable, Sendable {
    public private(set) var step: WeeklyReviewStep
    /// The steps the user skipped.
    public private(set) var skipped: Set<WeeklyReviewStep>
    /// True once the last step has been left.
    public private(set) var isFinished: Bool

    public init(step: WeeklyReviewStep = .otherPayments) {
        self.step = step
        skipped = []
        isFinished = false
    }

    /// The step's place in the review, counted from 1.
    public var stepNumber: Int { step.rawValue + 1 }
    public var stepCount: Int { WeeklyReviewStep.allCases.count }
    public var isFirstStep: Bool { step == WeeklyReviewStep.allCases.first }
    public var isLastStep: Bool { step == WeeklyReviewStep.allCases.last }

    /// Leaves the current step as looked at and goes to the next (or finishes).
    public mutating func next() {
        guard !isFinished else { return }
        skipped.remove(step)
        advance()
    }

    /// Leaves the current step without looking at it and goes to the next (or finishes).
    public mutating func skip() {
        guard !isFinished else { return }
        skipped.insert(step)
        advance()
    }

    /// Goes back one step. Nothing happens on the first step or once the review is finished.
    public mutating func back() {
        guard !isFinished, let previous = WeeklyReviewStep(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    private mutating func advance() {
        if let following = WeeklyReviewStep(rawValue: step.rawValue + 1) {
            step = following
        } else {
            isFinished = true
        }
    }
}
