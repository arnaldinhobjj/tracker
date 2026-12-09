import Foundation

/// How one category's spending compares with an earlier period.
public struct CategoryChange: Hashable, Sendable {
    public var category: SpendCategory
    public var currentMinor: Int
    public var previousMinor: Int

    public var changeMinor: Int { currentMinor - previousMinor }

    public init(category: SpendCategory, currentMinor: Int, previousMinor: Int) {
        self.category = category
        self.currentMinor = currentMinor
        self.previousMinor = previousMinor
    }
}

extension SpendingInsights {
    /// The merchant paid most often (at least twice); on a tie, the one with more spending, then
    /// the name.
    public static func mostFrequentMerchant(_ transactions: [BankTransaction]) -> MerchantSpend? {
        topMerchants(transactions, limit: .max)
            .filter { $0.paymentCount >= 2 }
            .min { a, b in
                if a.paymentCount != b.paymentCount { return a.paymentCount > b.paymentCount }
                if a.amountMinor != b.amountMinor { return a.amountMinor > b.amountMinor }
                return a.merchant < b.merchant
            }
    }

    /// The category up most against `previous` (net spend per category over the earlier period),
    /// by at least £1. Categories with nothing then are left out (there's no "before" to compare).
    public static func biggestCategoryRise(current: [CategorySpend], previous: [SpendCategory: Int]) -> CategoryChange? {
        current.compactMap { spend -> CategoryChange? in
            guard let before = previous[spend.category], before > 0, spend.amountMinor - before >= 100 else { return nil }
            return CategoryChange(category: spend.category, currentMinor: spend.amountMinor, previousMinor: before)
        }
        .min { $0.changeMinor != $1.changeMinor ? $0.changeMinor > $1.changeMinor : $0.category.rawValue < $1.category.rawValue }
    }

    /// Net spend from the start of the week containing `now` (the calendar's first weekday) up to `now`.
    public static func weekToDateMinor(_ transactions: [BankTransaction], now: Date, calendar: Calendar = .current) -> Int {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= start && $0.timestamp <= now })
    }
}

extension BudgetCalculator {
    /// Budgets with nothing spent against them yet, in the order given.
    public static func unused(_ statuses: [BudgetStatus]) -> [BudgetStatus] {
        statuses.filter { $0.spentMinor <= 0 }
    }
}

extension CSVExport {
    public static let weekdayHeader = ["Weekday", "Spent", "Payments", "Average payment"]

    /// Net spending and the number of payments on each day of the week, starting with the
    /// calendar's first weekday. Weekday names are English, so the file reads the same anywhere.
    public static func weekdaySummary(_ transactions: [BankTransaction], calendar: Calendar = .current) -> String {
        var spent: [Int: Int] = [:]
        var payments: [Int: Int] = [:]
        var paid: [Int: Int] = [:]
        for transaction in transactions {
            let weekday = calendar.component(.weekday, from: transaction.timestamp)
            if SpendingCalculator.isSpend(transaction) {
                spent[weekday, default: 0] += transaction.amountMinor
                paid[weekday, default: 0] += transaction.amountMinor
                payments[weekday, default: 0] += 1
            } else if SpendingCalculator.isRefund(transaction) {
                spent[weekday, default: 0] -= transaction.amountMinor
            }
        }
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let rows = (0..<7).map { offset -> [String] in
            let weekday = (calendar.firstWeekday - 1 + offset) % 7 + 1
            let count = payments[weekday] ?? 0
            return [names[weekday - 1], decimal(spent[weekday] ?? 0), String(count),
                    count > 0 ? decimal(Int((Double(paid[weekday] ?? 0) / Double(count)).rounded())) : ""]
        }
        return document([weekdayHeader] + rows)
    }
}
