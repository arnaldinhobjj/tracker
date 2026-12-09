import Foundation

/// Spending on weekends against weekdays over some days.
public struct WeekendSplit: Hashable, Sendable {
    public var weekendMinor: Int
    public var weekendDays: Int
    public var weekdayMinor: Int
    public var weekdayDays: Int

    public init(weekendMinor: Int, weekendDays: Int, weekdayMinor: Int, weekdayDays: Int) {
        self.weekendMinor = weekendMinor
        self.weekendDays = weekendDays
        self.weekdayMinor = weekdayMinor
        self.weekdayDays = weekdayDays
    }

    /// Per weekend day; nil with none counted.
    public var weekendPerDayMinor: Int? {
        weekendDays > 0 ? Int((Double(weekendMinor) / Double(weekendDays)).rounded()) : nil
    }

    /// Per weekday; nil with none counted.
    public var weekdayPerDayMinor: Int? {
        weekdayDays > 0 ? Int((Double(weekdayMinor) / Double(weekdayDays)).rounded()) : nil
    }
}

/// Money back: refunds counted against spending.
public struct Refunds: Hashable, Sendable {
    public var count: Int
    public var totalMinor: Int

    public init(count: Int, totalMinor: Int) {
        self.count = count
        self.totalMinor = totalMinor
    }
}

extension SpendingInsights {
    /// Splits `daily` into weekend and weekday spending, counting only days from `firstDay` (days
    /// before DayLedger's first transaction are unknown, not spending nothing). Nil when no day is
    /// counted.
    public static func weekendSplit(_ daily: [DailySpend], since firstDay: Date?,
                                    calendar: Calendar = .current) -> WeekendSplit? {
        guard let firstDay else { return nil }
        let start = calendar.startOfDay(for: firstDay)
        let counted = daily.filter { $0.day >= start }
        guard !counted.isEmpty else { return nil }
        var split = WeekendSplit(weekendMinor: 0, weekendDays: 0, weekdayMinor: 0, weekdayDays: 0)
        for day in counted {
            if calendar.isDateInWeekend(day.day) {
                split.weekendMinor += day.amountMinor
                split.weekendDays += 1
            } else {
                split.weekdayMinor += day.amountMinor
                split.weekdayDays += 1
            }
        }
        split.weekendMinor = max(0, split.weekendMinor)
        split.weekdayMinor = max(0, split.weekdayMinor)
        return split
    }

    /// Refunds among `transactions`.
    public static func refunds(_ transactions: [BankTransaction]) -> Refunds {
        let refunds = transactions.filter(SpendingCalculator.isRefund)
        return Refunds(count: refunds.count, totalMinor: refunds.reduce(0) { $0 + $1.amountMinor })
    }
}

extension YearSoFar {
    /// The year's spending per month so far, counting the current month as a whole one (so it
    /// reads low early in a month). `now` is a date in the year.
    public func averagePerMonthMinor(now: Date, calendar: Calendar = .current) -> Int? {
        guard calendar.component(.year, from: now) == year else { return nil }
        let months = calendar.component(.month, from: now)
        guard months > 0 else { return nil }
        return Int((Double(totalMinor) / Double(months)).rounded())
    }
}

extension RecurringPaymentDetector {
    /// What the latest price rises add a year, across `payments`.
    public static func yearlyPriceRiseMinor(_ payments: [RecurringPayment]) -> Int {
        payments.reduce(0) { total, payment in
            guard let rise = payment.priceRiseMinor else { return total }
            switch payment.cadence {
            case .weekly: return total + rise * 52
            case .monthly: return total + rise * 12
            case .yearly: return total + rise
            }
        }
    }
}

extension CSVExport {
    public static let budgetHeader = ["Month", "Category", "Budget", "Spent", "Left"]

    /// The month's budgets, spent and left (negative when over). Months are `yyyy-MM`.
    public static func budgets(_ statuses: [BudgetStatus], month: Date, calendar: Calendar = .current) -> String {
        let key = monthKey(month, calendar)
        let rows = statuses.map {
            [key, $0.category.displayName, decimal($0.limitMinor), decimal(max(0, $0.spentMinor)), decimal($0.remainingMinor)]
        }
        return document([budgetHeader] + rows)
    }
}

extension WidgetSnapshot {
    /// Yesterday and a typical day, for Siri and the daily summary.
    public struct RecentDays: Codable, Equatable, Sendable {
        /// Start of the day the figures were worked out on ("today").
        public var day: Date
        /// Nil when DayLedger's history starts after yesterday began.
        public var yesterdayMinor: Int?
        /// Average day over the last 30 days DayLedger has.
        public var typicalDayMinor: Int?
        /// This week so far, today included. Missing in snapshots written by earlier versions.
        public var thisWeekMinor: Int?
        /// Today's largest single purchase. Missing in snapshots written by earlier versions.
        public var biggestTodayMerchant: String?
        public var biggestTodayMinor: Int?

        public init(day: Date, yesterdayMinor: Int?, typicalDayMinor: Int?, thisWeekMinor: Int? = nil,
                    biggestTodayMerchant: String? = nil, biggestTodayMinor: Int? = nil) {
            self.day = day
            self.yesterdayMinor = yesterdayMinor
            self.typicalDayMinor = typicalDayMinor
            self.thisWeekMinor = thisWeekMinor
            self.biggestTodayMerchant = biggestTodayMerchant
            self.biggestTodayMinor = biggestTodayMinor
        }
    }
}
