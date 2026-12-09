import Foundation

extension SpendingInsights {
    /// Net spending per purchase. Nil without purchases, or with nothing spent once refunds are
    /// taken off.
    public static func averagePurchaseMinor(_ transactions: [BankTransaction]) -> Int? {
        let count = purchaseCount(transactions)
        let net = SpendingCalculator.netSpendMinor(transactions)
        guard count > 0, net > 0 else { return nil }
        return Int((Double(net) / Double(count)).rounded())
    }

    /// The part of the day at least half of the timed payments fall in, with three or more to go
    /// on. Nil when there's no clear one.
    public static func usualTimeOfDay(_ transactions: [BankTransaction], calendar: Calendar = .current) -> TimeOfDaySpend.Part? {
        let parts = byTimeOfDay(transactions, calendar: calendar)
        let total = parts.reduce(0) { $0 + $1.paymentCount }
        guard total >= 3, let top = parts.max(by: { $0.paymentCount < $1.paymentCount }),
              top.paymentCount * 2 >= total,
              parts.filter({ $0.paymentCount == top.paymentCount }).count == 1 else { return nil }
        return top.part
    }
}

extension BudgetCalculator {
    /// The share of spending (in categories that can have a budget) that went to categories with
    /// one, as a whole percentage. Nil without budgets or spending.
    public static func budgetedSharePercent(budgets: [SpendCategory: Int], spending: [CategorySpend]) -> Int? {
        let budgetable = spending.filter { budgetableCategories.contains($0.category) && $0.amountMinor > 0 }
        let total = budgetable.reduce(0) { $0 + $1.amountMinor }
        let budgeted = budgetable.filter { (budgets[$0.category] ?? 0) > 0 }.reduce(0) { $0 + $1.amountMinor }
        guard total > 0, budgets.values.contains(where: { $0 > 0 }) else { return nil }
        return Int((Double(budgeted) * 100 / Double(total)).rounded())
    }
}

extension RecurringPaymentDetector {
    /// The day of the month most monthly payments are next due on, when at least two share it
    /// and no other day has as many.
    public static func busiestDayOfMonth(_ payments: [RecurringPayment], calendar: Calendar = .current) -> (day: Int, count: Int)? {
        let counts = Dictionary(grouping: payments.filter { $0.cadence == .monthly }) { calendar.component(.day, from: $0.nextExpected) }
            .mapValues(\.count)
        guard let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), top.value >= 2,
              counts.values.filter({ $0 == top.value }).count == 1 else { return nil }
        return (top.key, top.value)
    }
}

extension CSVExport {
    public static let categoryTotalsHeader = ["Category", "Spent", "Purchases"]

    /// Net spending and purchases per category, biggest first (categories netting to nothing
    /// left out).
    public static func categoryTotals(_ transactions: [BankTransaction]) -> String {
        let counts = Dictionary(grouping: transactions.filter(SpendingCalculator.isSpend), by: \.category).mapValues(\.count)
        let rows = SpendingInsights.byCategory(transactions).map { spend in
            [spend.category.displayName, decimal(spend.amountMinor), String(counts[spend.category] ?? 0)]
        }
        return document([categoryTotalsHeader] + rows)
    }
}
