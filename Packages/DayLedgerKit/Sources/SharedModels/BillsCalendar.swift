import Foundation

/// One expected payment on one day of the bills calendar.
public struct BillsCalendarEntry: Hashable, Sendable, Identifiable {
    public var payment: RecurringPayment
    /// The start of the day it is expected.
    public var date: Date

    public var id: String { "\(payment.id)|\(Int(date.timeIntervalSinceReferenceDate))" }

    public init(payment: RecurringPayment, date: Date) {
        self.payment = payment
        self.date = date
    }
}

/// One day of the bills calendar: the regular payments expected that day and whether pay is
/// expected too.
public struct BillsCalendarDay: Hashable, Sendable, Identifiable {
    /// The start of the day.
    public var date: Date
    /// The day of the month, 1 to 31.
    public var day: Int
    /// Payments expected that day, largest first. Empty for days already gone.
    public var entries: [BillsCalendarEntry]
    /// Pay is expected that day (an estimate from recent paydays).
    public var isPayday: Bool
    public var isToday: Bool
    /// Before today: nothing is still expected.
    public var isPast: Bool

    public var id: Date { date }

    /// What the day's payments add up to, in minor units.
    public var totalMinor: Int { entries.reduce(0) { $0 + $1.payment.amountMinor } }

    public init(date: Date, day: Int, entries: [BillsCalendarEntry], isPayday: Bool, isToday: Bool, isPast: Bool) {
        self.date = date
        self.day = day
        self.entries = entries
        self.isPayday = isPayday
        self.isToday = isToday
        self.isPast = isPast
    }
}

/// A month of the bills calendar, laid out for a seven-column grid.
public struct BillsCalendarMonth: Hashable, Sendable {
    /// The start of the month.
    public var month: Date
    /// Empty cells before day 1, so day 1 sits under its weekday (respects the calendar's
    /// first weekday).
    public var leadingBlankDays: Int
    public var days: [BillsCalendarDay]

    /// What the payments still expected this month add up to, in minor units.
    public var totalMinor: Int { days.reduce(0) { $0 + $1.totalMinor } }
    /// How many payments are still expected this month.
    public var paymentCount: Int { days.reduce(0) { $0 + $1.entries.count } }
    /// Days pay is expected on this month.
    public var paydays: [Date] { days.filter(\.isPayday).map(\.date) }
    /// The first day that still has a payment expected, if any.
    public var firstDayWithPayments: BillsCalendarDay? { days.first { !$0.entries.isEmpty } }

    public init(month: Date, leadingBlankDays: Int, days: [BillsCalendarDay]) {
        self.month = month
        self.leadingBlankDays = leadingBlankDays
        self.days = days
    }
}

/// Lays regular payments and the expected payday out on a month calendar.
///
/// Each payment is projected forward from its next expected date by its cadence (a week, a
/// calendar month or a year; a monthly payment on the 31st falls on the last day of shorter
/// months). The payday is projected a calendar month at a time. Only today and later count:
/// days already gone show nothing.
public enum BillsCalendar {
    /// How many months after this one the calendar can show. Further out, the guesses about
    /// what will still be paid get too rough.
    public static let monthsAhead = 2

    /// Upper bound on projected occurrences, so a bad date can never loop for long.
    static let maximumSteps = 600

    /// The start of each month the calendar can show: this month and the next `monthsAhead`.
    public static func months(now: Date, calendar: Calendar = .current) -> [Date] {
        guard let start = calendar.dateInterval(of: .month, for: now)?.start else { return [] }
        return (0...monthsAhead).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }
    }

    /// The days a payment is expected from `start` (inclusive) to `end` (exclusive), as starts of
    /// days, earliest first.
    ///
    /// Steps are counted from the last payment when the next expected date is one cadence after
    /// it, so a payment on 31 January expected on 29 February comes back to 31 March rather than
    /// sticking to the 29th.
    public static func occurrences(of payment: RecurringPayment, from start: Date, to end: Date,
                                   calendar: Calendar = .current) -> [Date] {
        func advance(_ step: Int, _ base: Date) -> Date? {
            switch payment.cadence {
            case .weekly: calendar.date(byAdding: .day, value: 7 * step, to: base)
            case .monthly: calendar.date(byAdding: .month, value: step, to: base)
            case .yearly: calendar.date(byAdding: .year, value: step, to: base)
            }
        }
        let next = calendar.startOfDay(for: payment.nextExpected)
        let last = calendar.startOfDay(for: payment.lastPaid)
        let anchoredOnLast = advance(1, last).map { calendar.startOfDay(for: $0) } == next
        let dates = projected(from: anchoredOnLast ? last : next, from: start, to: end, calendar: calendar, advance: advance)
        return dates.filter { $0 >= next }
    }

    /// The payments to lay out: the regular ones plus any from `extra` (such as yearly renewals
    /// found in a longer history) that aren't already among them.
    public static func payments(_ regular: [RecurringPayment], adding extra: [RecurringPayment]) -> [RecurringPayment] {
        var seen = Set(regular.map(\.id))
        return regular + extra.filter { seen.insert($0.id).inserted }
    }

    /// The month containing `date`, with the payments and paydays still expected from today on.
    public static func month(containing date: Date, payments: [RecurringPayment], nextPayday: Date?,
                             now: Date, calendar: Calendar = .current) -> BillsCalendarMonth? {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return nil }
        let today = calendar.startOfDay(for: now)
        let from = max(interval.start, today)

        var byDay: [Date: [BillsCalendarEntry]] = [:]
        if from < interval.end {
            for payment in payments {
                for day in occurrences(of: payment, from: from, to: interval.end, calendar: calendar) {
                    byDay[day, default: []].append(BillsCalendarEntry(payment: payment, date: day))
                }
            }
        }
        let paydays: Set<Date> = nextPayday.map { payday in
            from < interval.end
                ? Set(projected(from: payday, from: from, to: interval.end, calendar: calendar) { step, base in
                    calendar.date(byAdding: .month, value: step, to: base)
                })
                : []
        } ?? []

        var days: [BillsCalendarDay] = []
        var day = interval.start
        while day < interval.end {
            let entries = (byDay[day] ?? []).sorted {
                $0.payment.amountMinor != $1.payment.amountMinor
                    ? $0.payment.amountMinor > $1.payment.amountMinor : $0.payment.merchant < $1.payment.merchant
            }
            days.append(BillsCalendarDay(date: day, day: calendar.component(.day, from: day), entries: entries,
                                         isPayday: paydays.contains(day), isToday: day == today, isPast: day < today))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = calendar.startOfDay(for: next) // Where a clock change skips midnight, see SpendingCalendar.

        }

        return BillsCalendarMonth(month: interval.start,
                                  leadingBlankDays: leadingBlankDays(monthStart: interval.start, calendar: calendar),
                                  days: days)
    }

    /// Empty cells before day 1 of the month starting at `monthStart`, so day 1 sits under its
    /// weekday in a grid whose weeks start on the calendar's first weekday.
    public static func leadingBlankDays(monthStart: Date, calendar: Calendar = .current) -> Int {
        let weekday = calendar.component(.weekday, from: monthStart)
        return (weekday - calendar.firstWeekday + 7) % 7
    }

    // MARK: Totals

    /// Every day in the month containing `date` that a payment falls due, paid or not, as starts of
    /// days, earliest first: the days already paid this month (stepped back from the last payment
    /// by its cadence) and the days still expected (from the next expected date on).
    public static func dueDates(of payment: RecurringPayment, inMonthContaining date: Date,
                                calendar: Calendar = .current) -> [Date] {
        guard let interval = calendar.dateInterval(of: .month, for: date) else { return [] }
        let next = calendar.startOfDay(for: payment.nextExpected)
        let last = calendar.startOfDay(for: payment.lastPaid)
        var paid: [Date] = []
        if last < next {
            for step in 0..<maximumSteps {
                let value: Int
                let component: Calendar.Component
                switch payment.cadence {
                case .weekly: (component, value) = (.day, -7 * step)
                case .monthly: (component, value) = (.month, -step)
                case .yearly: (component, value) = (.year, -step)
                }
                guard let earlier = calendar.date(byAdding: component, value: value, to: last) else { break }
                let day = calendar.startOfDay(for: earlier)
                if day < interval.start { break }
                if day < interval.end { paid.append(day) }
            }
        }
        let expected = occurrences(of: payment, from: interval.start, to: interval.end, calendar: calendar)
        return Array(Set(paid + expected)).sorted()
    }

    /// What `payments` add up to over the whole month containing `date`: the days already paid
    /// as well as those still expected, in minor units.
    public static func monthTotalDueMinor(_ payments: [RecurringPayment], inMonthContaining date: Date,
                                          calendar: Calendar = .current) -> Int {
        payments.reduce(0) { total, payment in
            total + payment.amountMinor * dueDates(of: payment, inMonthContaining: date, calendar: calendar).count
        }
    }

    /// The payments still expected from today to the end of this week (weeks start on the
    /// calendar's first weekday): what they add up to, in minor units, and how many there are.
    public static func dueThisWeek(_ payments: [RecurringPayment], now: Date,
                                   calendar: Calendar = .current) -> (totalMinor: Int, count: Int) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return (0, 0) }
        let today = calendar.startOfDay(for: now)
        var total = 0
        var count = 0
        for payment in payments {
            let days = occurrences(of: payment, from: today, to: week.end, calendar: calendar)
            total += payment.amountMinor * days.count
            count += days.count
        }
        return (total, count)
    }

    /// The whole month's total due for each kind of regular payment (bills and subscriptions).
    public static func monthTotalDueMinor(_ payments: [RecurringPayment], kinds: RegularPaymentKinds,
                                          inMonthContaining date: Date,
                                          calendar: Calendar = .current) -> [RegularPaymentKind: Int] {
        let split = kinds.split(payments)
        var totals: [RegularPaymentKind: Int] = [:]
        for kind in RegularPaymentKind.allCases {
            totals[kind] = monthTotalDueMinor(split.payments(kind), inMonthContaining: date, calendar: calendar)
        }
        return totals
    }

    /// The very short weekday names ("M", "T", …) in the order the calendar's weeks start.
    public static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }

    /// Starts of days from `base` stepped by `advance`, kept when in [`start`, `end`).
    private static func projected(from base: Date, from start: Date, to end: Date, calendar: Calendar,
                                  advance: (Int, Date) -> Date?) -> [Date] {
        let base = calendar.startOfDay(for: base)
        var dates: [Date] = []
        for step in 0..<maximumSteps {
            guard let next = advance(step, base) else { break }
            let day = calendar.startOfDay(for: next)
            if day >= end { break }
            if day >= start { dates.append(day) }
        }
        return dates
    }
}
