import Foundation

/// The last seven days (today included) against the seven before.
public struct SevenDays: Hashable, Sendable {
    public var thisMinor: Int
    public var previousMinor: Int

    public var changeMinor: Int { thisMinor - previousMinor }

    public init(thisMinor: Int, previousMinor: Int) {
        self.thisMinor = thisMinor
        self.previousMinor = previousMinor
    }
}

/// A merchant's first payment DayLedger has against its latest.
public struct FirstAndLatestPayment: Hashable, Sendable {
    public var firstMinor: Int
    public var firstDate: Date
    public var latestMinor: Int
    public var latestDate: Date

    public init(firstMinor: Int, firstDate: Date, latestMinor: Int, latestDate: Date) {
        self.firstMinor = firstMinor
        self.firstDate = firstDate
        self.latestMinor = latestMinor
        self.latestDate = latestDate
    }
}

extension SpendingInsights {
    /// The largest refund (money back from a purchase). Nil without one.
    public static func biggestRefund(_ transactions: [BankTransaction]) -> BankTransaction? {
        transactions.filter(SpendingCalculator.isRefund)
            .max { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.timestamp < $1.timestamp }
    }

    /// Net spending over the last seven days (today included, up to `now`) and the seven days
    /// before. Nil unless DayLedger's history (from `firstDay`) covers all fourteen days.
    public static func sevenDays(_ transactions: [BankTransaction], now: Date, firstDay: Date?,
                                 calendar: Calendar = .current) -> SevenDays? {
        let today = calendar.startOfDay(for: now)
        guard let firstDay,
              let start = calendar.date(byAdding: .day, value: -6, to: today),
              let previousStart = calendar.date(byAdding: .day, value: -13, to: today),
              calendar.startOfDay(for: firstDay) <= previousStart else { return nil }
        let this = SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= start && $0.timestamp <= now })
        let previous = SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= previousStart && $0.timestamp < start })
        return SevenDays(thisMinor: max(0, this), previousMinor: max(0, previous))
    }

    /// The first and latest payment counted in spending, when they're for different amounts
    /// (nothing to say otherwise). Nil with fewer than two.
    public static func firstAndLatestPayment(_ transactions: [BankTransaction]) -> FirstAndLatestPayment? {
        let payments = transactions.filter(SpendingCalculator.isSpend).sorted { $0.timestamp < $1.timestamp }
        guard payments.count >= 2, let first = payments.first, let latest = payments.last,
              first.amountMinor != latest.amountMinor else { return nil }
        return FirstAndLatestPayment(firstMinor: first.amountMinor, firstDate: first.timestamp,
                                     latestMinor: latest.amountMinor, latestDate: latest.timestamp)
    }

    /// Net spending on Saturdays and Sundays.
    public static func weekendMinor(_ transactions: [BankTransaction], calendar: Calendar = .current) -> Int {
        SpendingCalculator.netSpendMinor(transactions.filter { calendar.isDateInWeekend($0.timestamp) })
    }
}

extension BudgetCalculator {
    /// The budget nearest its limit without going over (something spent). Nil without one.
    public static func closestToLimit(_ statuses: [BudgetStatus]) -> BudgetStatus? {
        statuses.filter { $0.level != .over && $0.spentMinor > 0 && $0.limitMinor > 0 }
            .max { $0.fraction != $1.fraction ? $0.fraction < $1.fraction : $0.category.rawValue > $1.category.rawValue }
    }
}

extension RecurringPaymentDetector {
    /// How many payments repeat weekly, monthly and yearly, in that order, leaving out none.
    public static func countsByCadence(_ payments: [RecurringPayment]) -> [(cadence: RecurringPayment.Cadence, count: Int)] {
        RecurringPayment.Cadence.allCases.compactMap { cadence in
            let count = payments.filter { $0.cadence == cadence }.count
            return count > 0 ? (cadence, count) : nil
        }
    }

    /// What `payments` add up to (each at its latest amount).
    public static func totalMinor(_ payments: [RecurringPayment]) -> Int {
        payments.reduce(0) { $0 + $1.amountMinor }
    }
}

extension CSVExport {
    public static let dailyHeader = ["Date", "Spent", "Purchases"]

    /// Net spending and purchases per day, oldest first, for days with either. Days are in the
    /// calendar's time zone.
    public static func dailyTotals(_ transactions: [BankTransaction], calendar: Calendar = .current) -> String {
        let byDay = Dictionary(grouping: transactions) { calendar.startOfDay(for: $0.timestamp) }
        let rows = byDay.keys.sorted().compactMap { day -> [String]? in
            let dayTransactions = byDay[day] ?? []
            let spent = SpendingCalculator.netSpendMinor(dayTransactions)
            let purchases = SpendingInsights.purchaseCount(dayTransactions)
            guard spent != 0 || purchases > 0 else { return nil }
            return [CSVExport.day(day, calendar.timeZone), decimal(spent), String(purchases)]
        }
        return document([dailyHeader] + rows)
    }
}
