import Foundation

/// Today against the daily allowance: what the month's budgets leave for each remaining day, and
/// how much of today's share is already spent. Shown as Today's "left to spend today" card.
public struct DailyAllowance: Hashable, Sendable {
    public enum Level: Sendable, Hashable {
        /// Below 80% of today's allowance.
        case onTrack
        /// 80% or more, not over.
        case nearLimit
        /// More spent than today's allowance (or nothing was left for today to begin with).
        case over
    }

    /// What today could take when the day began: what the budgets had left, shared evenly over
    /// the days remaining in the month (today included). 0 when the budgets were already used up.
    public var allowanceMinor: Int
    /// Spent today in the budgeted categories (refunds netted per category, never below 0).
    public var spentTodayMinor: Int

    public init(allowanceMinor: Int, spentTodayMinor: Int) {
        self.allowanceMinor = max(0, allowanceMinor)
        self.spentTodayMinor = max(0, spentTodayMinor)
    }

    /// Left to spend today; negative when over.
    public var leftMinor: Int { allowanceMinor - spentTodayMinor }

    /// How far over today's allowance; 0 when within it.
    public var overMinor: Int { max(0, -leftMinor) }

    /// Spent as a share of the allowance, from 0 to 1 (1 when over, or when nothing was left for today).
    public var fraction: Double {
        guard allowanceMinor > 0 else { return 1 }
        return min(1, Double(spentTodayMinor) / Double(allowanceMinor))
    }

    public var level: Level {
        if allowanceMinor == 0 || spentTodayMinor > allowanceMinor { return .over }
        if fraction >= BudgetCalculator.nearLimitFraction { return .nearLimit }
        return .onTrack
    }
}

extension BudgetCalculator {
    /// Today against the daily allowance. Nil without any budget, or when `now` isn't in `month`.
    ///
    /// The allowance is fixed when the day begins (budget left before today ÷ days left, today
    /// included), so spending during the day uses it up instead of shrinking it. Only the budgeted
    /// categories count, on both sides: a payment in a category without a budget doesn't touch it.
    ///
    /// - Parameters:
    ///   - transactions: The month's transactions (others are ignored).
    ///   - rollover: What each budget carries in from last month (`BudgetRollover.carries`).
    public static func dailyAllowance(budgets: [SpendCategory: Int], transactions: [BankTransaction],
                                      month: DateInterval, now: Date, calendar: Calendar = .current,
                                      rollover: [SpendCategory: Int] = [:]) -> DailyAllowance? {
        guard now >= month.start, now < month.end else { return nil }
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? month.end
        let inMonth = transactions.filter { $0.timestamp >= month.start && $0.timestamp < month.end }
        let before = inMonth.filter { $0.timestamp < today }
        let duringToday = inMonth.filter { $0.timestamp >= today && $0.timestamp < tomorrow }

        guard let summaryBefore = BudgetSummary(statuses(budgets: budgets, spending: SpendingInsights.byCategory(before), rollover: rollover)),
              let summaryToday = BudgetSummary(statuses(budgets: budgets, spending: SpendingInsights.byCategory(duringToday)))
        else { return nil }

        let daysLeft = max(1, calendar.dateComponents([.day], from: today, to: month.end).day ?? 1)
        return DailyAllowance(allowanceMinor: max(0, summaryBefore.remainingMinor) / daysLeft,
                              spentTodayMinor: summaryToday.spentMinor)
    }
}
