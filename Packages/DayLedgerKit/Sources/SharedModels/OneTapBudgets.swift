import Foundation

extension BudgetCalculator {
    /// Full months of history the Budgets card wants before it offers budgets from your average.
    public static let oneTapBudgetMonths = 2

    /// Whether the Budgets card offers "Set budgets from my average": no budgets yet, and
    /// DayLedger's history (from `earliest`, its first transaction) covers at least two full
    /// months before the one containing `now`.
    public static func offersBudgetsFromAverage(hasBudgets: Bool, earliest: Date?, now: Date,
                                                calendar: Calendar = .current) -> Bool {
        guard !hasBudgets, let earliest,
              let thisMonth = calendar.dateInterval(of: .month, for: now)?.start,
              let needed = calendar.date(byAdding: .month, value: -oneTapBudgetMonths, to: thisMonth) else { return false }
        return earliest <= needed
    }
}
