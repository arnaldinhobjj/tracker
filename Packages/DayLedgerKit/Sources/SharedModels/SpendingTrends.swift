import Foundation

extension SpendingInsights {
    /// Categories with at least `minimumMinor` of spending over the comparison period and none
    /// now, the biggest then first.
    public static func quietCategories(current: [CategorySpend], previous: [SpendCategory: Int],
                                       minimumMinor: Int = 1_000) -> [SpendCategory] {
        let now = Set(current.filter { $0.amountMinor > 0 }.map(\.category))
        return previous
            .filter { $0.value >= minimumMinor && !now.contains($0.key) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key.rawValue < $1.key.rawValue }
            .map(\.key)
    }

    /// How many months in a row, up to the last of `months` (oldest first, finished months
    /// only), each had more spending than the month before. Zero when the last didn't.
    public static func risingMonths(_ months: [MonthlySpend]) -> Int {
        var count = 0
        for (before, after) in zip(months, months.dropFirst()).reversed() {
            guard before.amountMinor > 0, after.amountMinor > before.amountMinor else { break }
            count += 1
        }
        return count
    }

    /// Whole days from `date` to `now`, by the calendar (0 on the same day).
    public static func daysSince(_ date: Date, now: Date, calendar: Calendar = .current) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0)
    }
}

extension RecurringPayment {
    /// How much the latest payment went down by, if it did.
    public var priceCutMinor: Int? {
        guard let previousAmountMinor, amountMinor < previousAmountMinor else { return nil }
        return previousAmountMinor - amountMinor
    }
}

extension RecurringPaymentDetector {
    /// Payments whose latest amount is lower than the one before, biggest cut first.
    public static func priceCuts(_ payments: [RecurringPayment]) -> [RecurringPayment] {
        payments.filter { $0.priceCutMinor != nil }
            .sorted { ($0.priceCutMinor ?? 0) != ($1.priceCutMinor ?? 0) ? ($0.priceCutMinor ?? 0) > ($1.priceCutMinor ?? 0)
                                                                         : $0.merchant < $1.merchant }
    }

    /// What recent price cuts save a year.
    public static func yearlyPriceCutMinor(_ payments: [RecurringPayment]) -> Int {
        payments.reduce(0) { total, payment in
            guard let cut = payment.priceCutMinor else { return total }
            switch payment.cadence {
            case .weekly: return total + cut * 52
            case .monthly: return total + cut * 12
            case .yearly: return total + cut
            }
        }
    }
}

extension BudgetCalculator {
    /// How far over their limits the over-budget categories are, together.
    public static func totalOverMinor(_ statuses: [BudgetStatus]) -> Int {
        statuses.filter { $0.level == .over }.reduce(0) { $0 + ($1.spentMinor - $1.limitMinor) }
    }
}

extension CSVExport {
    public static let largePaymentsHeader = ["Date", "Merchant", "Amount", "Currency", "Category"]

    /// Payments counted in spending of at least `minimumMinor`, oldest first.
    public static func largePayments(_ transactions: [BankTransaction], minimumMinor: Int,
                                     timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { SpendingCalculator.isSpend($0) && $0.amountMinor >= minimumMinor }
            .sorted { $0.timestamp < $1.timestamp }
            .map { transaction in
                [
                    day(transaction.timestamp, timeZone),
                    text(transaction.merchant),
                    decimal(transaction.amountMinor),
                    transaction.currency,
                    transaction.category.displayName,
                ]
            }
        return document([largePaymentsHeader] + rows)
    }
}
