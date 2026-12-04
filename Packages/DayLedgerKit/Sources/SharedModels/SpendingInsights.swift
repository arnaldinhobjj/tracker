import Foundation

/// Net spend in one category over a period.
public struct CategorySpend: Hashable, Sendable, Identifiable {
    public var category: SpendCategory
    /// Spending minus refunds, in minor units. Always positive (categories that net to zero or
    /// less aren't listed).
    public var amountMinor: Int

    public var id: SpendCategory { category }

    public init(category: SpendCategory, amountMinor: Int) {
        self.category = category
        self.amountMinor = amountMinor
    }
}

/// Net spend on one calendar day. Can be negative on a day of refunds.
public struct DailySpend: Hashable, Sendable, Identifiable {
    /// Start of the day.
    public var day: Date
    public var amountMinor: Int

    public var id: Date { day }

    public init(day: Date, amountMinor: Int) {
        self.day = day
        self.amountMinor = amountMinor
    }
}

/// Net spend over one calendar month.
public struct MonthlySpend: Hashable, Sendable, Identifiable {
    /// Start of the month.
    public var month: Date
    public var amountMinor: Int

    public var id: Date { month }

    public init(month: Date, amountMinor: Int) {
        self.month = month
        self.amountMinor = amountMinor
    }
}

/// Summaries for the Insights screen. Uses the same rules as the Today total
/// (`SpendingCalculator`): debits count except transfers, refunds reduce spending.
/// Days without spending in a month, and the run of them up to now.
public struct NoSpendDays: Hashable, Sendable {
    public var count: Int
    /// Consecutive no-spend days ending with the last day counted (yesterday, for this month).
    public var streak: Int

    public init(count: Int, streak: Int) {
        self.count = count
        self.streak = streak
    }
}

public enum SpendingInsights {
    /// Where this month's spending is heading if it carries on at the same pace: what's been spent
    /// so far, scaled up by how much of the month has gone. Nil in the first week (too little to go
    /// on), outside the month, or with nothing spent.
    public static func projectedMonthEndMinor(spentMinor: Int, month: DateInterval, now: Date) -> Int? {
        guard spentMinor > 0, month.duration > 0, now > month.start, now < month.end else { return nil }
        let elapsed = now.timeIntervalSince(month.start)
        guard elapsed >= minimumProjectionDays * 24 * 60 * 60 else { return nil }
        return Int((Double(spentMinor) * month.duration / elapsed).rounded())
    }

    public static let minimumProjectionDays: Double = 7

    /// Days with no net spending among `daily`, counting only days from `firstDay` (the first
    /// transaction DayLedger has: earlier days aren't "no spend", just unknown) and before
    /// `today` (still going). Nil when there are no days to count.
    public static func noSpendDays(_ daily: [DailySpend], since firstDay: Date, before today: Date?,
                                   calendar: Calendar = .current) -> NoSpendDays? {
        let start = calendar.startOfDay(for: firstDay)
        let end = today.map { calendar.startOfDay(for: $0) }
        let counted = daily.filter { $0.day >= start && (end == nil || $0.day < end!) }
        guard !counted.isEmpty else { return nil }
        let streak = counted.reversed().prefix { $0.amountMinor <= 0 }.count
        return NoSpendDays(count: counted.filter { $0.amountMinor <= 0 }.count, streak: streak)
    }

    /// The calendar month containing `date`.
    public static func month(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: .month, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 24 * 60 * 60)
    }

    /// The month before the one starting at `month.start`.
    public static func previousMonth(before month: DateInterval, calendar: Calendar = .current) -> DateInterval {
        let start = calendar.date(byAdding: .month, value: -1, to: month.start) ?? month.start
        return self.month(containing: start, calendar: calendar)
    }

    /// The month after the one starting at `month.start`.
    public static func nextMonth(after month: DateInterval, calendar: Calendar = .current) -> DateInterval {
        self.month(containing: month.end, calendar: calendar)
    }

    /// Net spend per category, largest first. Refunds reduce their own category; a category that
    /// nets to zero or less is left out. Transfers and income never count.
    public static func byCategory(_ transactions: [BankTransaction]) -> [CategorySpend] {
        var totals: [SpendCategory: Int] = [:]
        for transaction in transactions {
            if SpendingCalculator.isSpend(transaction) {
                totals[transaction.category, default: 0] += transaction.amountMinor
            } else if SpendingCalculator.isRefund(transaction) {
                totals[transaction.category, default: 0] -= transaction.amountMinor
            }
        }
        return totals
            .filter { $0.value > 0 }
            .map { CategorySpend(category: $0.key, amountMinor: $0.value) }
            .sorted { $0.amountMinor != $1.amountMinor ? $0.amountMinor > $1.amountMinor : $0.category.rawValue < $1.category.rawValue }
    }

    /// Net spend for every day of `interval` up to and including the day of `now` (days with no
    /// spending are zero), oldest first.
    public static func daily(_ transactions: [BankTransaction], in interval: DateInterval, now: Date,
                             calendar: Calendar = .current) -> [DailySpend] {
        var byDay: [Date: Int] = [:]
        for transaction in transactions where interval.contains(transaction.timestamp) && transaction.timestamp < interval.end {
            let day = calendar.startOfDay(for: transaction.timestamp)
            if SpendingCalculator.isSpend(transaction) {
                byDay[day, default: 0] += transaction.amountMinor
            } else if SpendingCalculator.isRefund(transaction) {
                byDay[day, default: 0] -= transaction.amountMinor
            }
        }
        let lastDay = min(calendar.startOfDay(for: now), calendar.startOfDay(for: interval.end.addingTimeInterval(-1)))
        var days: [DailySpend] = []
        var day = calendar.startOfDay(for: interval.start)
        while day <= lastDay {
            days.append(DailySpend(day: day, amountMinor: byDay[day] ?? 0))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return days
    }

    /// Net spend for `count` months ending with `last` (oldest first), each month starting at
    /// its first day. Months with no spending are zero.
    public static func monthly(_ transactions: [BankTransaction], count: Int, endingWith last: DateInterval,
                               calendar: Calendar = .current) -> [MonthlySpend] {
        var months: [DateInterval] = [last]
        while months.count < count {
            months.insert(previousMonth(before: months[0], calendar: calendar), at: 0)
        }
        return months.map { month in
            MonthlySpend(month: month.start, amountMinor: SpendingCalculator.netSpendMinor(
                transactions.filter { $0.timestamp >= month.start && $0.timestamp < month.end }))
        }
    }

    /// The average of the months that have any spending, leaving out `excluding` (the month still
    /// in progress, which would pull the average down). Nil with none to average.
    public static func averageMinor(_ months: [MonthlySpend], excluding: Date? = nil) -> Int? {
        let counted = months.filter { $0.amountMinor != 0 && $0.month != excluding }
        guard !counted.isEmpty else { return nil }
        return Int((Double(counted.reduce(0) { $0 + $1.amountMinor }) / Double(counted.count)).rounded())
    }

    /// Net spend over the first `dayCount` days of `month` (to compare this month so far with the
    /// same stretch of last month).
    public static func netSpendMinor(_ transactions: [BankTransaction], firstDays dayCount: Int, of month: DateInterval,
                                     calendar: Calendar = .current) -> Int {
        SpendingCalculator.netSpendMinor(self.transactions(transactions, firstDays: dayCount, of: month, calendar: calendar))
    }

    /// The transactions in the first `dayCount` days of `month`.
    public static func transactions(_ transactions: [BankTransaction], firstDays dayCount: Int, of month: DateInterval,
                                    calendar: Calendar = .current) -> [BankTransaction] {
        let end = min(calendar.date(byAdding: .day, value: dayCount, to: month.start) ?? month.end, month.end)
        return transactions.filter { $0.timestamp >= month.start && $0.timestamp < end }
    }
}
