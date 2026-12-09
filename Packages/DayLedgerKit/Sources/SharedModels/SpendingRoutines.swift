import Foundation

/// Cash taken out in a period.
public struct CashWithdrawals: Hashable, Sendable {
    public var count: Int
    public var totalMinor: Int

    public init(count: Int, totalMinor: Int) {
        self.count = count
        self.totalMinor = totalMinor
    }
}

extension SpendingInsights {
    /// Cash withdrawals counted in spending (debits in the Cash category, not excluded).
    public static func cashWithdrawals(_ transactions: [BankTransaction]) -> CashWithdrawals {
        let cash = transactions.filter { SpendingCalculator.isSpend($0) && $0.category == .cash }
        return CashWithdrawals(count: cash.count, totalMinor: cash.reduce(0) { $0 + $1.amountMinor })
    }

    /// The longest run of consecutive no-spend days among `daily`, counting the same days as
    /// `noSpendDays` (from `firstDay`, before `today`). Zero without any.
    public static func longestNoSpendRun(_ daily: [DailySpend], since firstDay: Date, before today: Date?,
                                         calendar: Calendar = .current) -> Int {
        let start = calendar.startOfDay(for: firstDay)
        let end = today.map { calendar.startOfDay(for: $0) }
        var longest = 0
        var current = 0
        for day in daily.sorted(by: { $0.day < $1.day }) where day.day >= start && (end.map { day.day < $0 } ?? true) {
            current = day.amountMinor <= 0 ? current + 1 : 0
            longest = max(longest, current)
        }
        return longest
    }

    /// `partMinor` as a whole percentage of `wholeMinor`. Nil when the whole is zero or less, or
    /// the part is all of it (nothing worth saying).
    public static func sharePercent(_ partMinor: Int, of wholeMinor: Int) -> Int? {
        guard wholeMinor > 0, partMinor > 0, partMinor < wholeMinor else { return nil }
        return Int((Double(partMinor) * 100 / Double(wholeMinor)).rounded())
    }

    /// Average net spending a week over the `weeks` weeks before `before` (the start of a week).
    /// Nil unless DayLedger's history (from `firstDay`) covers all of them.
    public static func averageWeekMinor(_ transactions: [BankTransaction], weeks: Int, before: Date, firstDay: Date?,
                                        calendar: Calendar = .current) -> Int? {
        guard weeks > 0, let firstDay,
              let start = calendar.date(byAdding: .day, value: -7 * weeks, to: before),
              calendar.startOfDay(for: firstDay) <= start else { return nil }
        let spent = max(0, SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= start && $0.timestamp < before }))
        return Int((Double(spent) / Double(weeks)).rounded())
    }

    /// Days between paydays that look monthly.
    public static let monthlyPayGaps = 26...35

    /// When pay will most likely come in next: the latest payday plus the average gap between
    /// recent paydays (income of at least `paydayMinimumMinor`, one per day), when those gaps
    /// look monthly. Needs two or more paydays; nil when the estimate is already past.
    public static func nextPayday(_ transactions: [BankTransaction], now: Date, calendar: Calendar = .current) -> Date? {
        let paydays = Set(transactions
            .filter { $0.direction == .credit && $0.category == .income && !$0.isExcludedFromSpending
                && $0.amountMinor >= paydayMinimumMinor && $0.timestamp <= now }
            .map { calendar.startOfDay(for: $0.timestamp) })
            .sorted()
            .suffix(4)
        guard paydays.count >= 2, let last = paydays.last else { return nil }
        let days = zip(paydays, paydays.dropFirst()).map { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }
        guard days.allSatisfy(monthlyPayGaps.contains) else { return nil }
        let gap = Int((Double(days.reduce(0, +)) / Double(days.count)).rounded())
        guard let next = calendar.date(byAdding: .day, value: gap, to: last),
              next >= calendar.startOfDay(for: now) else { return nil }
        return next
    }
}

extension BudgetCalculator {
    /// The category with the most spending and no budget (transfers and income never count).
    public static func largestUnbudgeted(budgets: [SpendCategory: Int], spending: [CategorySpend]) -> CategorySpend? {
        spending
            .filter { budgetableCategories.contains($0.category) && (budgets[$0.category] ?? 0) <= 0 && $0.amountMinor > 0 }
            .max { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.category.rawValue > $1.category.rawValue }
    }
}

extension RecurringPaymentDetector {
    /// Yearly payments expected from the start of today to `days` days ahead, soonest first.
    public static func yearlyRenewals(_ payments: [RecurringPayment], within days: Int = 30, now: Date,
                                      calendar: Calendar = .current) -> [RecurringPayment] {
        upcoming(payments.filter { $0.cadence == .yearly }, now: now, withinDays: days, calendar: calendar)
    }
}

extension CSVExport {
    public static let notesHeader = ["Date", "Merchant", "Amount", "Currency", "Category", "Note"]

    /// Transactions with a note, oldest first. Amounts are signed (money out is negative).
    public static func notes(_ transactions: [BankTransaction], timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { !($0.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { $0.timestamp < $1.timestamp }
            .map { transaction in
                [
                    day(transaction.timestamp, timeZone),
                    text(transaction.merchant),
                    decimal(transaction.signedAmountMinor),
                    transaction.currency,
                    transaction.category.displayName,
                    text(transaction.note ?? ""),
                ]
            }
        return document([notesHeader] + rows)
    }
}
