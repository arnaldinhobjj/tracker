import Foundation

/// How long spending in the budgeted categories has stayed within the daily allowance.
///
/// Each day's allowance is what Today showed that morning: what was left in all budgets together,
/// shared evenly over the days left in the month (that day included). A day is within it when
/// the budgeted categories took no more than that. Spending less on one day raises the allowance
/// of the next; a new month starts again from the full budgets.
public struct UnderBudgetStreak: Hashable, Sendable {
    /// Finished days in a row within the allowance, ending yesterday. Zero when yesterday went
    /// over, or when today already has (the run is broken, whatever the rest of the day brings).
    public var currentDays: Int
    /// The longest run of finished days within the allowance, since the first transaction.
    public var bestDays: Int
    /// Today's allowance. Zero when the budgets were already used up this morning.
    public var todayAllowanceMinor: Int
    /// Spent in the budgeted categories so far today (refunds reduce it; can be negative).
    public var todaySpentMinor: Int

    public init(currentDays: Int, bestDays: Int, todayAllowanceMinor: Int, todaySpentMinor: Int) {
        self.currentDays = currentDays
        self.bestDays = bestDays
        self.todayAllowanceMinor = todayAllowanceMinor
        self.todaySpentMinor = todaySpentMinor
    }

    /// Today hasn't gone over its allowance yet, so the run can still grow.
    public var isTodaySafe: Bool { todaySpentMinor <= todayAllowanceMinor }

    /// What can still be spent today without breaking the run. Zero once today is over.
    public var todayLeftMinor: Int { max(0, todayAllowanceMinor - todaySpentMinor) }

    /// How much today has gone over its allowance. Zero while it hasn't.
    public var todayOverMinor: Int { max(0, todaySpentMinor - todayAllowanceMinor) }

    /// The run as it will stand tonight if nothing more is spent: the finished days plus today.
    /// Zero when today is already over.
    public var daysIfTodayHolds: Int { isTodaySafe ? currentDays + 1 : 0 }
}

extension BudgetCalculator {
    /// The under-budget streak up to `now`, from `transactions` and the budgets as they are now
    /// (budgets have no history, so past days are judged against today's limits).
    ///
    /// Days are counted from the first transaction on (earlier days are unknown, not under
    /// budget). Spending follows the budget rules: only categories with a budget count, refunds
    /// reduce their own category, excluded transactions are left out, and a category in credit
    /// counts as nothing spent rather than as money for the others.
    ///
    /// Nil without budgets, or without any transaction up to `now`.
    ///
    /// - Parameter rollover: The budgets that roll over (`BudgetRollover`): from the second month
    ///   in `transactions` on, each month's limit carries the month before's leftover or overspend,
    ///   so a day is judged against the same allowance Today shows.
    public static func underBudgetStreak(_ transactions: [BankTransaction], budgets: [SpendCategory: Int],
                                         now: Date, calendar: Calendar = .current,
                                         rollover: Set<SpendCategory> = []) -> UnderBudgetStreak? {
        let limits = budgets.filter { $0.value > 0 && budgetableCategories.contains($0.key) }
        let limitMinor = limits.values.reduce(0, +)
        guard limitMinor > 0, let first = transactions.map(\.timestamp).min(), first <= now else { return nil }
        let today = calendar.startOfDay(for: now)

        // Net movement per day and budgeted category.
        var byDay: [Date: [SpendCategory: Int]] = [:]
        for transaction in transactions where limits[transaction.category] != nil && transaction.timestamp <= now {
            let amount: Int
            if SpendingCalculator.isSpend(transaction) {
                amount = transaction.amountMinor
            } else if SpendingCalculator.isRefund(transaction) {
                amount = -transaction.amountMinor
            } else {
                continue
            }
            byDay[calendar.startOfDay(for: transaction.timestamp), default: [:]][transaction.category, default: 0] += amount
        }

        var current = 0
        var best = 0
        var todayAllowance = 0
        var todaySpent = 0
        // Months with any transaction: a month without one carries nothing into the next.
        let monthsWithTransactions = rollover.isEmpty ? [] : Set(transactions
            .filter { $0.id != WidgetSnapshot.Streak.historyStartID && $0.timestamp <= now }
            .map { SpendingInsights.month(containing: $0.timestamp, calendar: calendar).start })
        var month = SpendingInsights.month(containing: first, calendar: calendar)
        var monthTotals: [SpendCategory: Int] = [:]
        var monthLimitMinor = limitMinor
        // The first month starts with its full budgets on the day of the first transaction.
        var day = calendar.startOfDay(for: first)
        while day <= today {
            if day >= month.end {
                let carriesOver = monthsWithTransactions.contains(month.start)
                let previousTotals = monthTotals
                month = SpendingInsights.month(containing: day, calendar: calendar)
                monthTotals = [:]
                monthLimitMinor = limits.reduce(0) { total, budget in
                    let carry = carriesOver && rollover.contains(budget.key)
                        ? BudgetRollover.carriedMinor(setMinor: budget.value, lastMonthSpentMinor: previousTotals[budget.key] ?? 0) : 0
                    return total + BudgetRollover.limitMinor(setMinor: budget.value, carriedMinor: carry)
                }
            }
            let spentBefore = monthTotals.values.reduce(0) { $0 + max(0, $1) }
            for (category, amount) in byDay[day] ?? [:] {
                monthTotals[category, default: 0] += amount
            }
            let spent = monthTotals.values.reduce(0) { $0 + max(0, $1) } - spentBefore
            let allowance = dailyAllowanceMinor(remainingMinor: monthLimitMinor - spentBefore, month: month, now: day,
                                                calendar: calendar) ?? 0
            if day == today {
                todayAllowance = allowance
                todaySpent = spent
            } else {
                current = spent <= allowance ? current + 1 : 0
                best = max(best, current)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        // Going over today ends the run, whatever the rest of the day brings.
        return UnderBudgetStreak(currentDays: todaySpent <= todayAllowance ? current : 0, bestDays: best,
                                 todayAllowanceMinor: todayAllowance, todaySpentMinor: todaySpent)
    }
}
