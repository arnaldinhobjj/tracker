import Foundation

/// The day with the most purchases, and how many.
public struct DayPurchases: Hashable, Sendable {
    public var day: Date
    public var count: Int

    public init(day: Date, count: Int) {
        self.day = day
        self.count = count
    }
}

extension SpendingInsights {
    /// The latest purchase the bank gave a time for, once two or more purchases have a time (with
    /// one, it would repeat the first purchase).
    public static func lastPurchase(_ transactions: [BankTransaction]) -> BankTransaction? {
        let timed = transactions.filter { $0.hasTime && SpendingCalculator.isSpend($0) }
        guard timed.count >= 2 else { return nil }
        return timed.max { $0.timestamp < $1.timestamp }
    }

    /// Spending per day on the days that had any, across two or more such days. Nil otherwise.
    public static func averagePerSpendingDayMinor(_ daily: [DailySpend]) -> Int? {
        let spending = daily.filter { $0.amountMinor > 0 }
        guard spending.count >= 2 else { return nil }
        return Int((Double(spending.reduce(0) { $0 + $1.amountMinor }) / Double(spending.count)).rounded())
    }

    /// The day with the most purchases, when it had three or more and purchases fell on more than
    /// one day (on a tie, the earliest day).
    public static func busiestDay(_ transactions: [BankTransaction], calendar: Calendar = .current) -> DayPurchases? {
        let counts = Dictionary(grouping: transactions.filter(SpendingCalculator.isSpend)) { calendar.startOfDay(for: $0.timestamp) }
            .mapValues(\.count)
        guard counts.count >= 2,
              let busiest = counts.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
              busiest.value >= 3 else { return nil }
        return DayPurchases(day: busiest.key, count: busiest.value)
    }

    /// The month with the least spending, among two or more months with spending, leaving out
    /// `excluding` (the month still under way). Nil when every month is the same.
    public static func lowestMonth(_ months: [MonthlySpend], excluding: Date? = nil) -> MonthlySpend? {
        guard let range = monthRange(months, excluding: excluding), range.highest.amountMinor > range.lowest.amountMinor else { return nil }
        return range.lowest
    }
}

extension RecurringPaymentDetector {
    /// The payment paid for longest (the earliest first payment), among two or more with a known
    /// first payment (on a tie, the first by name).
    public static func longestRunning(_ payments: [RecurringPayment]) -> RecurringPayment? {
        let known = payments.compactMap { payment in payment.firstPaid.map { (payment: payment, first: $0) } }
        guard known.count >= 2 else { return nil }
        return known.min { $0.first != $1.first ? $0.first < $1.first : $0.payment.merchant < $1.payment.merchant }?.payment
    }
}

extension CSVExport {
    public static let transfersHeader = ["Date", "Description", "Direction", "Amount", "Currency"]

    /// Transfers between accounts (kept out of spending), in and out, oldest first.
    public static func transfers(_ transactions: [BankTransaction], timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { $0.category == .transfer }
            .sorted { $0.timestamp < $1.timestamp }
            .map { [day($0.timestamp, timeZone), text($0.merchant), $0.direction == .credit ? "In" : "Out",
                    decimal($0.amountMinor), $0.currency] }
        return document([transfersHeader] + rows)
    }
}
