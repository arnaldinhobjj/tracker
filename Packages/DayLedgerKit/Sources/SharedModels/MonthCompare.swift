import Foundation

/// One category in "Compare two months": what it came to in each month and the difference.
public struct MonthCompareRow: Hashable, Sendable, Identifiable {
    public let category: SpendCategory
    public let firstMinor: Int
    public let secondMinor: Int

    public var id: SpendCategory { category }
    /// Second month minus first: positive when spending went up.
    public var changeMinor: Int { secondMinor - firstMinor }

    public init(category: SpendCategory, firstMinor: Int, secondMinor: Int) {
        self.category = category
        self.firstMinor = firstMinor
        self.secondMinor = secondMinor
    }
}

/// Compares two months' spending category by category, counted as everywhere else
/// (`SpendingInsights.byCategory`: refunds reduce their category, transfers and income never count).
public enum MonthCompare {
    /// How many months back the month pickers go.
    public static let maxMonths = 24

    /// Every category spent on in either month, biggest change first (either way), then by name.
    public static func rows(first: [BankTransaction], second: [BankTransaction]) -> [MonthCompareRow] {
        var firstTotals: [SpendCategory: Int] = [:]
        for spend in SpendingInsights.byCategory(first) { firstTotals[spend.category] = spend.amountMinor }
        var secondTotals: [SpendCategory: Int] = [:]
        for spend in SpendingInsights.byCategory(second) { secondTotals[spend.category] = spend.amountMinor }
        return Set(firstTotals.keys).union(secondTotals.keys)
            .map { MonthCompareRow(category: $0, firstMinor: firstTotals[$0] ?? 0, secondMinor: secondTotals[$0] ?? 0) }
            .sorted { lhs, rhs in
                let left = abs(lhs.changeMinor), right = abs(rhs.changeMinor)
                return left != right ? left > right : lhs.category.displayName < rhs.category.displayName
            }
    }

    /// Both months' totals (net spending), first then second.
    public static func totals(_ rows: [MonthCompareRow]) -> (firstMinor: Int, secondMinor: Int) {
        rows.reduce((0, 0)) { ($0.0 + $1.firstMinor, $0.1 + $1.secondMinor) }
    }

    /// The months to choose from, newest first: from the month of the first known payment (at most
    /// `maxMonths` back) to this month. Each is the first moment of the month.
    public static func months(earliest: Date?, now: Date, calendar: Calendar = .current) -> [Date] {
        let thisMonth = SpendingInsights.month(containing: now, calendar: calendar).start
        let first = earliest.map { SpendingInsights.month(containing: $0, calendar: calendar).start } ?? thisMonth
        var months: [Date] = []
        var month = thisMonth
        while month >= first, months.count < maxMonths {
            months.append(month)
            guard let previous = calendar.date(byAdding: .month, value: -1, to: month) else { break }
            month = previous
        }
        return months
    }
}
