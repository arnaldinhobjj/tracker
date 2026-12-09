import Foundation

extension SpendingInsights {
    /// Net spend in the same month a year before `month`: its first `dayCount` days, or the whole
    /// month when nil. Nil when DayLedger's history (`earliest`) starts after that month began, so
    /// a month it only partly knows isn't shown as cheaper than it was.
    public static func sameMonthLastYearMinor(_ transactions: [BankTransaction], month: DateInterval, firstDays dayCount: Int?,
                                              earliest: Date?, calendar: Calendar = .current) -> Int? {
        guard let earliest, let start = calendar.date(byAdding: .year, value: -1, to: month.start) else { return nil }
        let lastYear = self.month(containing: start, calendar: calendar)
        guard calendar.startOfDay(for: earliest) <= lastYear.start else { return nil }
        let counted = dayCount.map { self.transactions(transactions, firstDays: $0, of: lastYear, calendar: calendar) }
            ?? transactions.filter { $0.timestamp >= lastYear.start && $0.timestamp < lastYear.end }
        return SpendingCalculator.netSpendMinor(counted)
    }

    /// What's still pending among the payments counted in spending.
    public static func pendingSpendMinor(_ transactions: [BankTransaction]) -> Int {
        transactions.filter { $0.isPending && SpendingCalculator.isSpend($0) }.reduce(0) { $0 + $1.amountMinor }
    }

    /// How many different merchants were paid ("NETFLIX.COM" and "Netflix" are one).
    public static func merchantCount(_ transactions: [BankTransaction]) -> Int {
        Set(transactions.filter(SpendingCalculator.isSpend).map { RecurringPaymentDetector.merchantKey($0.merchant) }).count
    }

    /// The month with the most spending among `months` (on a tie the later month). Nil without two
    /// months with spending to compare, or when they're all the same.
    public static func highestMonth(_ months: [MonthlySpend]) -> MonthlySpend? {
        guard let range = monthRange(months), range.highest.amountMinor > range.lowest.amountMinor else { return nil }
        return range.highest
    }
}

extension BudgetCalculator {
    /// Where the budgeted categories are heading against their budgets by the end of `month` if
    /// spending carries on at the same pace: positive when over, negative when under. Nil without
    /// budgets or a projection (the first week, or nothing spent in them yet).
    public static func projectedAgainstBudgetsMinor(_ statuses: [BudgetStatus], month: DateInterval, now: Date) -> Int? {
        guard !statuses.isEmpty else { return nil }
        let spent = statuses.reduce(0) { $0 + max(0, $1.spentMinor) }
        let limit = statuses.reduce(0) { $0 + $1.limitMinor }
        guard let projected = SpendingInsights.projectedMonthEndMinor(spentMinor: spent, month: month, now: now) else { return nil }
        return projected - limit
    }

    /// Left in all budgets together for each remaining day of `month` (today included). Nil
    /// without budgets or with nothing left.
    public static func leftPerDayMinor(_ statuses: [BudgetStatus], month: DateInterval, now: Date,
                                       calendar: Calendar = .current) -> Int? {
        guard let summary = BudgetSummary(statuses) else { return nil }
        return dailyAllowanceMinor(remainingMinor: summary.remainingMinor, month: month, now: now, calendar: calendar)
    }
}

extension RecurringPaymentDetector {
    /// Regular payments that are later than their schedule allows (a monthly one over 35 days
    /// since the last payment) but not yet dropped as stopped: worth checking whether they were
    /// cancelled. Longest overdue first.
    public static func mayHaveStopped(_ payments: [RecurringPayment], now: Date, calendar: Calendar = .current) -> [RecurringPayment] {
        let today = calendar.startOfDay(for: now)
        return payments.filter { payment in
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: payment.lastPaid), to: today).day ?? 0
            return days > payment.cadence.allowedGaps.upperBound
        }
        .sorted { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
    }
}

extension CSVExport {
    public static let recurringHeader = ["Merchant", "Category", "Every", "Amount", "Last paid", "Next expected",
                                         "Yearly cost", "Payments seen"]

    /// Regular payments, soonest next payment first. Dates are `yyyy-MM-dd` in `timeZone`.
    public static func recurringPayments(_ payments: [RecurringPayment], timeZone: TimeZone = .current) -> String {
        let rows = payments
            .sorted { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
            .map { payment in
                [
                    text(payment.merchant),
                    payment.category.displayName,
                    payment.cadence.csvName,
                    decimal(payment.amountMinor),
                    day(payment.lastPaid, timeZone),
                    day(payment.nextExpected, timeZone),
                    decimal(payment.yearlyCostMinor),
                    String(payment.occurrences),
                ]
            }
        return document([recurringHeader] + rows)
    }
}

extension RecurringPayment.Cadence {
    /// "week", "month" or "year".
    var csvName: String {
        switch self {
        case .weekly: return "week"
        case .monthly: return "month"
        case .yearly: return "year"
        }
    }
}

extension WidgetSnapshot.MonthTotal {
    /// The month's largest single purchase, for Siri. Nil in snapshots written by earlier
    /// versions, or with no purchases.
    public var biggestPurchase: BiggestPurchase? {
        guard let biggestPurchaseMerchant, let biggestPurchaseMinor else { return nil }
        return BiggestPurchase(merchant: biggestPurchaseMerchant, amountMinor: biggestPurchaseMinor, date: biggestPurchaseDate)
    }

    public struct BiggestPurchase: Equatable, Sendable {
        public var merchant: String
        public var amountMinor: Int
        public var date: Date?
    }
}
