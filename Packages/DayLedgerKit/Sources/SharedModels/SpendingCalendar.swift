import Foundation

/// One day of the spending calendar.
public struct SpendingCalendarDay: Hashable, Sendable, Identifiable {
    /// The start of the day.
    public var date: Date
    /// The day of the month, 1 to 31.
    public var day: Int
    /// Net spending that day (refunds taken off), in minor units. Can be negative.
    public var amountMinor: Int
    /// How much was spent against the month's typical day: 0 for nothing, then 1 (well under a
    /// typical day) to `SpendingCalendar.levelCount` (more than twice a typical day).
    public var level: Int
    /// A finished day with no net spending, counted from the first day DayLedger has payments for.
    public var isNoSpend: Bool
    public var isToday: Bool
    /// After today: nothing to show yet.
    public var isFuture: Bool
    /// Before the first payment DayLedger has: not "no spend", just unknown.
    public var isBeforeHistory: Bool

    public var id: Date { date }

    public init(date: Date, day: Int, amountMinor: Int, level: Int, isNoSpend: Bool,
                isToday: Bool, isFuture: Bool, isBeforeHistory: Bool) {
        self.date = date
        self.day = day
        self.amountMinor = amountMinor
        self.level = level
        self.isNoSpend = isNoSpend
        self.isToday = isToday
        self.isFuture = isFuture
        self.isBeforeHistory = isBeforeHistory
    }
}

/// A month of the spending calendar, laid out for a seven-column grid.
public struct SpendingCalendarMonth: Hashable, Sendable {
    /// The start of the month.
    public var month: Date
    /// Empty cells before day 1, so day 1 sits under its weekday.
    public var leadingBlankDays: Int
    public var days: [SpendingCalendarDay]
    /// The month's typical spending day (the median of days with spending), in minor units. Nil
    /// when nothing was spent. The shading is measured against it.
    public var typicalDayMinor: Int?

    /// Net spending over the month so far, in minor units.
    public var totalMinor: Int { days.reduce(0) { $0 + $1.amountMinor } }
    /// Finished days with no spending.
    public var noSpendCount: Int { days.filter(\.isNoSpend).count }
    /// Days with spending.
    public var spendingDayCount: Int { days.filter { $0.amountMinor > 0 }.count }
    /// The day with the most spending, if anything was spent.
    public var biggestDay: SpendingCalendarDay? {
        days.filter { $0.amountMinor > 0 }.max { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.date > $1.date }
    }

    public init(month: Date, leadingBlankDays: Int, days: [SpendingCalendarDay], typicalDayMinor: Int?) {
        self.month = month
        self.leadingBlankDays = leadingBlankDays
        self.days = days
        self.typicalDayMinor = typicalDayMinor
    }
}

/// Lays a month's spending out on a calendar, each day shaded by how it compares with the
/// month's typical spending day.
///
/// Spending is counted as everywhere else in DayLedger: payments that count as spending, less
/// refunds (`SpendingCalculator`). A finished day with nothing spent is a no-spend day, from the
/// first day DayLedger has payments for (earlier days are unknown) up to yesterday (today is
/// still going).
public enum SpendingCalendar {
    /// How many shades of spending there are (not counting "nothing spent").
    public static let levelCount = 4

    /// The shade for a day's spending against a typical day: 0 for nothing (or refunds only),
    /// 1 up to half a typical day, 2 up to a typical day, 3 up to twice one, 4 beyond.
    public static func level(amountMinor: Int, typicalDayMinor: Int?) -> Int {
        guard amountMinor > 0 else { return 0 }
        guard let typical = typicalDayMinor, typical > 0 else { return 2 }
        if amountMinor * 2 <= typical { return 1 }
        if amountMinor <= typical { return 2 }
        if amountMinor <= typical * 2 { return 3 }
        return 4
    }

    /// The median of the amounts above zero (the lower middle one for an even count), or nil
    /// when none are. A median, so one big shop doesn't make every other day look small.
    public static func typicalDayMinor(_ amounts: [Int]) -> Int? {
        let spent = amounts.filter { $0 > 0 }.sorted()
        guard !spent.isEmpty else { return nil }
        return spent[(spent.count - 1) / 2]
    }

    /// The start of each month the calendar can show, oldest first: from the month of the first
    /// payment DayLedger has (this month when there's none) to this month. `including` reaches
    /// further back, for a month opened from Insights before the first payment.
    public static func months(earliest: Date?, including: Date? = nil, now: Date,
                              calendar: Calendar = .current) -> [Date] {
        guard let current = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        let starts = [earliest, including].compactMap { $0 }
            .compactMap { calendar.dateInterval(of: .month, for: min($0, now))?.start }
        let first = starts.min() ?? current
        var months: [Date] = []
        var month = first
        while month <= current, months.count < 1_200 {
            months.append(month)
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return months
    }

    /// The month containing `date`, from `transactions` (any range: those outside the month are
    /// ignored). `earliest` is the first payment DayLedger has, for where no-spend days start.
    public static func month(containing date: Date, transactions: [BankTransaction], earliest: Date?,
                             now: Date, calendar: Calendar = .current) -> SpendingCalendarMonth? {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return nil }
        let today = calendar.startOfDay(for: now)
        let historyStart = earliest.map { calendar.startOfDay(for: $0) }

        var byDay: [Date: Int] = [:]
        for transaction in transactions where transaction.timestamp >= interval.start && transaction.timestamp < interval.end {
            let day = calendar.startOfDay(for: transaction.timestamp)
            if SpendingCalculator.isSpend(transaction) {
                byDay[day, default: 0] += transaction.amountMinor
            } else if SpendingCalculator.isRefund(transaction) {
                byDay[day, default: 0] -= transaction.amountMinor
            }
        }

        var dates: [Date] = []
        var day = interval.start
        while day < interval.end {
            dates.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            // Back to the start of the day: where a clock change skips midnight, a day starts at
            // 01:00 and adding a day to it would stay at 01:00 for the rest of the month.
            day = calendar.startOfDay(for: next)
        }
        let typical = typicalDayMinor(dates.filter { $0 <= today }.map { byDay[$0] ?? 0 })

        let days = dates.map { date -> SpendingCalendarDay in
            let isFuture = date > today
            let amount = isFuture ? 0 : byDay[date] ?? 0
            let isBeforeHistory = historyStart.map { date < $0 } ?? true
            return SpendingCalendarDay(
                date: date, day: calendar.component(.day, from: date), amountMinor: amount,
                level: level(amountMinor: amount, typicalDayMinor: typical),
                isNoSpend: !isFuture && date < today && !isBeforeHistory && amount <= 0,
                isToday: date == today, isFuture: isFuture, isBeforeHistory: isBeforeHistory && amount <= 0
            )
        }
        return SpendingCalendarMonth(month: interval.start,
                                     leadingBlankDays: BillsCalendar.leadingBlankDays(monthStart: interval.start, calendar: calendar),
                                     days: days, typicalDayMinor: typical)
    }

    /// The payments that make up a day's spending (spending and refunds), latest first.
    public static func payments(on day: Date, in transactions: [BankTransaction],
                                calendar: Calendar = .current) -> [BankTransaction] {
        let start = calendar.startOfDay(for: day)
        return transactions
            .filter { calendar.startOfDay(for: $0.timestamp) == start }
            .filter { SpendingCalculator.isSpend($0) || SpendingCalculator.isRefund($0) }
            .sorted { $0.timestamp > $1.timestamp }
    }
}
