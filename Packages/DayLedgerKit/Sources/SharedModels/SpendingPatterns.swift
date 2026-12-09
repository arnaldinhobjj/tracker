import Foundation

/// The highest and lowest of some months.
public struct MonthRange: Hashable, Sendable {
    public var highest: MonthlySpend
    public var lowest: MonthlySpend

    public init(highest: MonthlySpend, lowest: MonthlySpend) {
        self.highest = highest
        self.lowest = lowest
    }
}

extension SpendingInsights {
    /// Average days between the payments counted in spending, rounded; nil with fewer than two.
    public static func averageDaysBetweenPayments(_ transactions: [BankTransaction]) -> Int? {
        let times = transactions.filter(SpendingCalculator.isSpend).map(\.timestamp).sorted()
        guard times.count >= 2, let first = times.first, let last = times.last else { return nil }
        let days = last.timeIntervalSince(first) / 86_400 / Double(times.count - 1)
        return max(1, Int(days.rounded()))
    }

    /// The highest and lowest months with any spending, leaving out `excluding` (the month still
    /// going). Nil with fewer than two to compare; on a tie the later month is named.
    public static func monthRange(_ months: [MonthlySpend], excluding: Date? = nil) -> MonthRange? {
        let counted = months.filter { $0.amountMinor > 0 && $0.month != excluding }
        guard counted.count >= 2,
              let highest = counted.max(by: { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.month < $1.month }),
              let lowest = counted.min(by: { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.month > $1.month })
        else { return nil }
        return MonthRange(highest: highest, lowest: lowest)
    }

    /// Net spend per category, keyed by `SpendCategory` raw value (for the widget snapshot).
    public static func byCategoryRaw(_ transactions: [BankTransaction]) -> [String: Int] {
        Dictionary(byCategory(transactions).map { ($0.category.rawValue, $0.amountMinor) }, uniquingKeysWith: +)
    }
}

extension MerchantHistory {
    /// How `amountMinor` compares with the previous payment's amount (positive when more).
    public func changeFromPreviousMinor(_ amountMinor: Int) -> Int? {
        previousAmountMinor.map { amountMinor - $0 }
    }
}

extension RecurringPaymentDetector {
    /// The regular payment due soonest from the start of today.
    public static func next(_ payments: [RecurringPayment], now: Date, calendar: Calendar = .current) -> RecurringPayment? {
        let today = calendar.startOfDay(for: now)
        return payments.filter { $0.nextExpected >= today }
            .min { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
    }
}

extension CSVExport {
    public static let yearlySummaryHeader = ["Year", "Category", "Spent"]

    /// Net spending by calendar year (oldest first) and category (largest first), with a total row
    /// for each year. Years with no spending are left out.
    public static func yearlySummary(_ transactions: [BankTransaction], calendar: Calendar = .current) -> String {
        let byYear = Dictionary(grouping: transactions) { calendar.component(.year, from: $0.timestamp) }
        var rows: [[String]] = []
        for year in byYear.keys.sorted() {
            let categories = SpendingInsights.byCategory(byYear[year] ?? [])
            guard !categories.isEmpty else { continue }
            for spend in categories {
                rows.append([String(year), spend.category.displayName, decimal(spend.amountMinor)])
            }
            rows.append([String(year), "All categories", decimal(categories.reduce(0) { $0 + $1.amountMinor })])
        }
        return document([yearlySummaryHeader] + rows)
    }
}
