import Foundation

/// The average and largest single payment among some transactions.
public struct PaymentStats: Hashable, Sendable {
    public var averageMinor: Int
    public var largestMinor: Int

    public init(averageMinor: Int, largestMinor: Int) {
        self.averageMinor = averageMinor
        self.largestMinor = largestMinor
    }
}

extension MoneyInAndOut {
    /// The share of money in that was left over (negative when more went out). Nil without
    /// any money in.
    public var savingsRate: Double? {
        guard inMinor > 0 else { return nil }
        return Double(differenceMinor) / Double(inMinor)
    }
}

extension SpendingCalculator {
    /// Average and largest of the payments counted in spending; nil with none.
    public static func paymentStats(_ transactions: [BankTransaction]) -> PaymentStats? {
        let amounts = transactions.filter(isSpend).map(\.amountMinor)
        guard let largest = amounts.max() else { return nil }
        let average = Int((Double(amounts.reduce(0, +)) / Double(amounts.count)).rounded())
        return PaymentStats(averageMinor: average, largestMinor: largest)
    }
}

extension SpendingInsights {
    /// Net spend per day over the `days` full days before `today`, counting only days from
    /// `firstDay` (DayLedger's first transaction) on. Nil when no day can be counted.
    public static func averageDailySpendMinor(_ transactions: [BankTransaction], days: Int, before today: Date,
                                              since firstDay: Date?, calendar: Calendar = .current) -> Int? {
        let end = calendar.startOfDay(for: today)
        guard days > 0, let firstDay, let start = calendar.date(byAdding: .day, value: -days, to: end) else { return nil }
        let from = max(start, calendar.startOfDay(for: firstDay))
        guard from < end else { return nil }
        let counted = calendar.dateComponents([.day], from: from, to: end).day ?? 0
        guard counted > 0 else { return nil }
        let net = SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= from && $0.timestamp < end })
        return max(0, Int((Double(net) / Double(counted)).rounded()))
    }

    /// Net spend on the same day last week up to the same time of day as `now`. Nil when
    /// DayLedger has nothing from that far back (`firstDay` after that day started).
    public static func sameTimeLastWeekMinor(_ transactions: [BankTransaction], now: Date, since firstDay: Date?,
                                             calendar: Calendar = .current) -> Int? {
        guard let firstDay, let then = calendar.date(byAdding: .day, value: -7, to: now) else { return nil }
        let dayStart = calendar.startOfDay(for: then)
        guard firstDay <= dayStart else { return nil }
        return SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= dayStart && $0.timestamp <= then })
    }

    /// Spending per day in `month`: so far (today included) for the current month, the whole
    /// month for a past one. Nil for a month that hasn't started.
    public static func averagePerDayMinor(totalMinor: Int, month: DateInterval, now: Date,
                                          calendar: Calendar = .current) -> Int? {
        guard now >= month.start else { return nil }
        let lastDay = now < month.end ? calendar.startOfDay(for: now) : calendar.startOfDay(for: month.end.addingTimeInterval(-1))
        let days = (calendar.dateComponents([.day], from: calendar.startOfDay(for: month.start), to: lastDay).day ?? 0) + 1
        guard days > 0 else { return nil }
        return Int((Double(totalMinor) / Double(days)).rounded())
    }
}

extension BudgetCalculator {
    /// Spending in categories that have no budget (transfers and income never count).
    public static func unbudgetedSpendMinor(budgets: [SpendCategory: Int], spending: [CategorySpend]) -> Int {
        spending
            .filter { budgetableCategories.contains($0.category) && (budgets[$0.category] ?? 0) <= 0 }
            .reduce(0) { $0 + $1.amountMinor }
    }
}

extension RecurringPaymentDetector {
    /// Payments expected from the start of today to the end of this month, soonest first.
    public static func stillToComeThisMonth(_ payments: [RecurringPayment], now: Date,
                                            calendar: Calendar = .current) -> [RecurringPayment] {
        let today = calendar.startOfDay(for: now)
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        return payments
            .filter { $0.nextExpected >= today && $0.nextExpected < month.end }
            .sorted { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
    }
}

extension CSVExport {
    public static let monthlySummaryHeader = ["Month", "Category", "Spent"]

    /// Net spending by month (oldest first) and category (largest first), with a total row for
    /// each month. Months are `yyyy-MM` in `calendar`'s time zone; months with no spending are
    /// left out.
    public static func monthlySummary(_ transactions: [BankTransaction], calendar: Calendar = .current) -> String {
        let byMonth = Dictionary(grouping: transactions) { SpendingInsights.month(containing: $0.timestamp, calendar: calendar).start }
        var rows: [[String]] = []
        for start in byMonth.keys.sorted() {
            let categories = SpendingInsights.byCategory(byMonth[start] ?? [])
            guard !categories.isEmpty else { continue }
            let month = monthKey(start, calendar)
            for spend in categories {
                rows.append([month, spend.category.displayName, decimal(spend.amountMinor)])
            }
            rows.append([month, "All categories", decimal(categories.reduce(0) { $0 + $1.amountMinor })])
        }
        return document([monthlySummaryHeader] + rows)
    }

    static func monthKey(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}

extension WidgetSnapshot {
    /// This month's spending so far, for Siri.
    public struct MonthTotal: Codable, Equatable, Sendable {
        /// Start of the month.
        public var month: Date
        public var spentMinor: Int
        /// The category with the most spending (`SpendCategory` raw value). Missing in snapshots
        /// written by earlier versions.
        public var topCategory: String?
        public var topCategoryMinor: Int?
        /// Spending per category (`SpendCategory` raw value). Missing in snapshots written by
        /// earlier versions.
        public var byCategory: [String: Int]?
        /// The month's largest single purchase. Missing in snapshots written by earlier versions.
        public var biggestPurchaseMerchant: String?
        public var biggestPurchaseMinor: Int?
        public var biggestPurchaseDate: Date?
        /// What the regular payments cost a month, and how many. Missing in snapshots written by
        /// earlier versions.
        public var regularPaymentsMonthlyMinor: Int?
        public var regularPaymentsCount: Int?

        public init(month: Date, spentMinor: Int, topCategory: String? = nil, topCategoryMinor: Int? = nil,
                    byCategory: [String: Int]? = nil, biggestPurchaseMerchant: String? = nil,
                    biggestPurchaseMinor: Int? = nil, biggestPurchaseDate: Date? = nil,
                    regularPaymentsMonthlyMinor: Int? = nil, regularPaymentsCount: Int? = nil) {
            self.month = month
            self.spentMinor = spentMinor
            self.topCategory = topCategory
            self.topCategoryMinor = topCategoryMinor
            self.byCategory = byCategory
            self.biggestPurchaseMerchant = biggestPurchaseMerchant
            self.biggestPurchaseMinor = biggestPurchaseMinor
            self.biggestPurchaseDate = biggestPurchaseDate
            self.regularPaymentsMonthlyMinor = regularPaymentsMonthlyMinor
            self.regularPaymentsCount = regularPaymentsCount
        }
    }
}
