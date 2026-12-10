import Foundation

extension SpendingInsights {
    /// How many of the days in `daily` had spending, counting days from `firstDay` (earlier ones
    /// are unknown) up to and including `today` (all of them when nil). Nil without any counted.
    public static func spendingDays(_ daily: [DailySpend], since firstDay: Date, through today: Date?,
                                    calendar: Calendar = .current) -> (days: Int, of: Int)? {
        let start = calendar.startOfDay(for: firstDay)
        let end = today.map { calendar.startOfDay(for: $0) }
        let counted = daily.filter { item in item.day >= start && (end.map { item.day <= $0 } ?? true) }
        guard !counted.isEmpty else { return nil }
        return (counted.filter { $0.amountMinor > 0 }.count, counted.count)
    }

    /// Net spending at merchants that aren't among `regular` payments (never below zero).
    public static func outsideRegularMinor(_ transactions: [BankTransaction], regular: [RecurringPayment]) -> Int {
        let keys = Set(regular.map { RecurringPaymentDetector.merchantKey($0.merchant) })
        return max(0, SpendingCalculator.netSpendMinor(transactions.filter { !keys.contains(RecurringPaymentDetector.merchantKey($0.merchant)) }))
    }
}

extension BudgetCalculator {
    /// The budget furthest over its limit, once two or more are over (on a tie, the first
    /// category).
    public static func mostOver(_ statuses: [BudgetStatus]) -> BudgetStatus? {
        let over = statuses.filter { $0.limitMinor > 0 && $0.level == .over }
        guard over.count >= 2 else { return nil }
        return over.min { $0.remainingMinor != $1.remainingMinor ? $0.remainingMinor < $1.remainingMinor : $0.category.rawValue < $1.category.rawValue }
    }
}

extension CSVExport {
    public static let incomeHeader = ["Date", "Description", "Amount", "Currency"]

    /// Money in sorted as Income (excluded payments left out), oldest first.
    public static func income(_ transactions: [BankTransaction], timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { $0.direction == .credit && $0.category == .income && !$0.isExcludedFromSpending }
            .sorted { $0.timestamp < $1.timestamp }
            .map { [day($0.timestamp, timeZone), text($0.merchant), decimal($0.amountMinor), $0.currency] }
        return document([incomeHeader] + rows)
    }
}
