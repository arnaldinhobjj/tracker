import Foundation

/// Spending in one part of the day.
public struct TimeOfDaySpend: Hashable, Sendable, Identifiable {
    public enum Part: String, CaseIterable, Sendable {
        /// 05:00–11:59, 12:00–16:59, 17:00–21:59 and 22:00–04:59.
        case morning, afternoon, evening, night

        init(hour: Int) {
            switch hour {
            case 5..<12: self = .morning
            case 12..<17: self = .afternoon
            case 17..<22: self = .evening
            default: self = .night
            }
        }
    }

    public var part: Part
    public var amountMinor: Int
    public var paymentCount: Int

    public var id: Part { part }

    public init(part: Part, amountMinor: Int, paymentCount: Int) {
        self.part = part
        self.amountMinor = amountMinor
        self.paymentCount = paymentCount
    }
}

extension SpendingInsights {
    /// Payments counted in spending, by part of the day, morning first. Only payments the bank
    /// gave a time for count (a date alone says nothing about the hour). Empty without any.
    public static func byTimeOfDay(_ transactions: [BankTransaction], calendar: Calendar = .current) -> [TimeOfDaySpend] {
        let timed = transactions.filter { $0.hasTime && SpendingCalculator.isSpend($0) }
        guard !timed.isEmpty else { return [] }
        let byPart = Dictionary(grouping: timed) { TimeOfDaySpend.Part(hour: calendar.component(.hour, from: $0.timestamp)) }
        return TimeOfDaySpend.Part.allCases.map { part in
            let payments = byPart[part] ?? []
            return TimeOfDaySpend(part: part, amountMinor: payments.reduce(0) { $0 + $1.amountMinor }, paymentCount: payments.count)
        }
    }

    /// The weekday (1 is Sunday) at least half of the payments fall on, with three or more
    /// payments to go on. Nil when there's no clear one.
    public static func usualWeekday(_ transactions: [BankTransaction], calendar: Calendar = .current) -> Int? {
        let payments = transactions.filter(SpendingCalculator.isSpend)
        guard payments.count >= 3 else { return nil }
        let counts = Dictionary(grouping: payments) { calendar.component(.weekday, from: $0.timestamp) }.mapValues(\.count)
        guard let top = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              top.value * 2 >= payments.count,
              counts.values.filter({ $0 == top.value }).count == 1 else { return nil }
        return top.key
    }

    /// How a projected month compares with a usual one (positive when more). Nil without both, or
    /// within £1.
    public static func projectedAgainstAverageMinor(projectedMinor: Int?, averageMinor: Int?) -> Int? {
        guard let projectedMinor, let averageMinor, averageMinor > 0 else { return nil }
        let difference = projectedMinor - averageMinor
        return abs(difference) < 100 ? nil : difference
    }
}

extension BudgetCalculator {
    /// Categories over budget now that also went over it last month (`lastMonth` is last month's
    /// net spend per category), in the order given.
    public static func overAgain(_ statuses: [BudgetStatus], lastMonth: [CategorySpend]) -> [SpendCategory] {
        let before = Dictionary(lastMonth.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        return statuses.filter { $0.level == .over && (before[$0.category] ?? 0) > $0.limitMinor }.map(\.category)
    }
}

extension RecurringPaymentDetector {
    /// What `payments` cost a day, on average over a year.
    public static func dailyCostMinor(_ payments: [RecurringPayment]) -> Int {
        Int((Double(yearlyTotalMinor(payments)) / 365).rounded())
    }
}

extension CSVExport {
    /// Net spending with a row per month (oldest first, `yyyy-MM`) and a column per category that
    /// has any, plus a total. Months with no spending are left out.
    public static func categoriesByMonth(_ transactions: [BankTransaction], calendar: Calendar = .current) -> String {
        let byMonth = Dictionary(grouping: transactions) { monthKey($0.timestamp, calendar) }
        var spending: [String: [SpendCategory: Int]] = [:]
        for (month, monthTransactions) in byMonth {
            let categories = SpendingInsights.byCategory(monthTransactions)
            guard !categories.isEmpty else { continue }
            spending[month] = Dictionary(categories.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        }
        let used = Set(spending.values.flatMap(\.keys))
        let columns = SpendCategory.allCases.filter(used.contains)
        let header = ["Month"] + columns.map(\.displayName) + ["Total"]
        let rows = spending.keys.sorted().map { month -> [String] in
            let amounts = spending[month] ?? [:]
            return [month] + columns.map { decimal(amounts[$0] ?? 0) } + [decimal(amounts.values.reduce(0, +))]
        }
        return document([header] + rows)
    }
}

extension WidgetSnapshot.MonthTotal {
    /// What the regular payments cost a month, and how many there are, for Siri. Nil in snapshots
    /// written by earlier versions.
    public var regularPayments: (monthlyMinor: Int, count: Int)? {
        guard let regularPaymentsMonthlyMinor, let regularPaymentsCount else { return nil }
        return (regularPaymentsMonthlyMinor, regularPaymentsCount)
    }
}
