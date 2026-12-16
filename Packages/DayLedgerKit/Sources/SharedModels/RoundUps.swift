import Foundation

/// The round-ups idea for savings goals: each spending payment last month rounded up to the next
/// pound, added together. DayLedger can't move money, so this is only a suggestion the user can
/// add to a goal by hand ("Add £X to this goal"); nothing happens automatically.
public struct RoundUps: Equatable, Sendable {
    /// The first day of the month the round-ups are for.
    public let month: Date
    /// What rounding every payment up to the next pound comes to, in minor units.
    public let totalMinor: Int
    /// How many payments were rounded up (whole-pound payments add nothing and aren't counted).
    public let paymentCount: Int

    public init(month: Date, totalMinor: Int, paymentCount: Int) {
        self.month = month
        self.totalMinor = totalMinor
        self.paymentCount = paymentCount
    }

    /// How much rounding one payment up to the next pound puts aside: 0 for a whole-pound amount.
    public static func roundUpMinor(_ amountMinor: Int) -> Int {
        guard amountMinor > 0 else { return 0 }
        let pennies = amountMinor % 100
        return pennies == 0 ? 0 : 100 - pennies
    }

    /// Last month's round-ups (the calendar month before the one `now` is in), counting only
    /// spending payments: no refunds, income, transfers or payments left out of spending.
    public static func lastMonth(_ transactions: [BankTransaction], now: Date,
                                 calendar: Calendar = .current) -> RoundUps {
        let range = lastMonthRange(now: now, calendar: calendar)
        var total = 0
        var count = 0
        for transaction in transactions
        where transaction.timestamp >= range.lowerBound && transaction.timestamp < range.upperBound
            && SpendingCalculator.isSpend(transaction) {
            let roundUp = roundUpMinor(transaction.amountMinor)
            guard roundUp > 0 else { continue }
            total += roundUp
            count += 1
        }
        return RoundUps(month: range.lowerBound, totalMinor: total, paymentCount: count)
    }

    /// The start of last month up to (not including) the start of this one.
    public static func lastMonthRange(now: Date, calendar: Calendar = .current) -> Range<Date> {
        let thisMonth = calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth
        return lastMonth..<thisMonth
    }

    /// "2026-11": the key a month's round-ups are remembered by once added to a goal.
    public static func monthKey(_ month: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: month)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }
}

/// Which goals last month's round-ups were already added to, so the page says so instead of
/// offering the same money twice. Kept in the app's preferences as goal ID → month key.
public struct AddedRoundUps: Equatable, Sendable {
    public static let key = "roundUps.added"

    private var months: [String: String]

    public init(defaults: UserDefaults) {
        months = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    public func wasAdded(goalID: String, month: Date, calendar: Calendar = .current) -> Bool {
        months[goalID] == RoundUps.monthKey(month, calendar: calendar)
    }

    public mutating func markAdded(goalID: String, month: Date, calendar: Calendar = .current) {
        months[goalID] = RoundUps.monthKey(month, calendar: calendar)
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(months, forKey: Self.key)
    }
}
