import Foundation

/// Spending since the latest pay (or other income) came in.
public struct PaydaySpend: Hashable, Sendable {
    /// When the income arrived.
    public var payday: Date
    public var incomeMinor: Int
    /// Net spending from then until now.
    public var spentMinor: Int
    /// Days counted, the payday and today included.
    public var days: Int

    public init(payday: Date, incomeMinor: Int, spentMinor: Int, days: Int) {
        self.payday = payday
        self.incomeMinor = incomeMinor
        self.spentMinor = spentMinor
        self.days = days
    }
}

/// Lots of little payments.
public struct SmallPurchases: Hashable, Sendable {
    public var count: Int
    public var totalMinor: Int

    public init(count: Int, totalMinor: Int) {
        self.count = count
        self.totalMinor = totalMinor
    }
}

/// A merchant's spending against the comparison period.
public struct MerchantChange: Hashable, Sendable, Identifiable {
    public var merchant: String
    public var currentMinor: Int
    public var previousMinor: Int

    public var changeMinor: Int { currentMinor - previousMinor }
    public var id: String { merchant }

    public init(merchant: String, currentMinor: Int, previousMinor: Int) {
        self.merchant = merchant
        self.currentMinor = currentMinor
        self.previousMinor = previousMinor
    }
}

/// How often a merchant has been paid, for a transaction's page.
public struct MerchantHistory: Hashable, Sendable {
    /// Payments counted in spending, this one included when it counts.
    public var paymentCount: Int
    /// The latest payment to the merchant before this one.
    public var previousPayment: Date?
    /// That payment's amount.
    public var previousAmountMinor: Int?

    public init(paymentCount: Int, previousPayment: Date?, previousAmountMinor: Int? = nil) {
        self.paymentCount = paymentCount
        self.previousPayment = previousPayment
        self.previousAmountMinor = previousAmountMinor
    }
}

extension SpendingInsights {
    /// Income credits smaller than this (interest, cashback) aren't a payday.
    public static let paydayMinimumMinor = 10_000
    /// Income older than this isn't looked for.
    public static let paydayLookbackDays = 40

    /// Spending since the latest income credit of at least `paydayMinimumMinor` in the last
    /// `paydayLookbackDays` days. Nil without one.
    public static func sincePayday(_ transactions: [BankTransaction], now: Date,
                                   calendar: Calendar = .current) -> PaydaySpend? {
        guard let earliest = calendar.date(byAdding: .day, value: -paydayLookbackDays, to: calendar.startOfDay(for: now)) else {
            return nil
        }
        let income = transactions
            .filter { $0.direction == .credit && $0.category == .income && !$0.isExcludedFromSpending
                && $0.amountMinor >= paydayMinimumMinor && $0.timestamp >= earliest && $0.timestamp <= now }
            .max { $0.timestamp < $1.timestamp }
        guard let income else { return nil }
        let spent = SpendingCalculator.netSpendMinor(transactions.filter { $0.timestamp >= income.timestamp && $0.timestamp <= now })
        let days = (calendar.dateComponents([.day], from: calendar.startOfDay(for: income.timestamp),
                                            to: calendar.startOfDay(for: now)).day ?? 0) + 1
        return PaydaySpend(payday: income.timestamp, incomeMinor: income.amountMinor, spentMinor: max(0, spent), days: max(1, days))
    }

    /// Payments under this are "small".
    public static let smallPurchaseLimitMinor = 500

    /// Payments counted in spending under `limitMinor` (refunds aren't taken off).
    public static func smallPurchases(_ transactions: [BankTransaction],
                                      under limitMinor: Int = smallPurchaseLimitMinor) -> SmallPurchases {
        let small = transactions.filter { SpendingCalculator.isSpend($0) && $0.amountMinor < limitMinor }
        return SmallPurchases(count: small.count, totalMinor: small.reduce(0) { $0 + $1.amountMinor })
    }

    /// Merchants spent with in `current` that weren't paid at all in `earlier`, largest first.
    /// Empty when DayLedger has no history from before (`hasEarlierHistory`): everything would
    /// look new.
    public static func newMerchants(_ current: [BankTransaction], earlier: [BankTransaction],
                                    hasEarlierHistory: Bool) -> [MerchantSpend] {
        guard hasEarlierHistory else { return [] }
        let known = Set(earlier.filter(SpendingCalculator.isSpend).map { RecurringPaymentDetector.merchantKey($0.merchant) })
        return topMerchants(current.filter { !known.contains(RecurringPaymentDetector.merchantKey($0.merchant)) }, limit: .max)
    }

    /// The day with the most spending (the earliest on a tie); nil when no day had any.
    public static func mostExpensiveDay(_ daily: [DailySpend]) -> DailySpend? {
        daily.filter { $0.amountMinor > 0 }
            .max { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.day > $1.day }
    }

    /// Merchants spent with in both periods whose spending went up by at least £1, biggest rise
    /// first.
    public static func merchantRises(current: [BankTransaction], previous: [BankTransaction],
                                     limit: Int = 3) -> [MerchantChange] {
        let before = Dictionary(topMerchants(previous, limit: .max).map { (RecurringPaymentDetector.merchantKey($0.merchant), $0.amountMinor) },
                                uniquingKeysWith: +)
        return topMerchants(current, limit: .max)
            .compactMap { spend -> MerchantChange? in
                guard let previous = before[RecurringPaymentDetector.merchantKey(spend.merchant)],
                      spend.amountMinor - previous >= 100 else { return nil }
                return MerchantChange(merchant: spend.merchant, currentMinor: spend.amountMinor, previousMinor: previous)
            }
            .sorted { $0.changeMinor != $1.changeMinor ? $0.changeMinor > $1.changeMinor : $0.merchant < $1.merchant }
            .prefix(max(0, limit))
            .map { $0 }
    }

    /// How many times the merchant of `transaction` has been paid (among `transaction` and
    /// `others` from the same merchant) and when, before it, it was last paid.
    public static func merchantHistory(of transaction: BankTransaction, others: [BankTransaction]) -> MerchantHistory {
        let payments = (others.filter { $0.id != transaction.id } + [transaction]).filter(SpendingCalculator.isSpend)
        let previous = payments.filter { $0.timestamp < transaction.timestamp }.max { $0.timestamp < $1.timestamp }
        return MerchantHistory(paymentCount: payments.count, previousPayment: previous?.timestamp,
                               previousAmountMinor: previous?.amountMinor)
    }
}

extension CSVExport {
    public static let merchantSummaryHeader = ["Merchant", "Payments", "Spent"]

    /// Net spending by merchant, largest first ("NETFLIX.COM" and "Netflix" are one merchant).
    public static func merchantSummary(_ transactions: [BankTransaction]) -> String {
        let rows = SpendingInsights.topMerchants(transactions, limit: .max).map {
            [text($0.merchant), String($0.paymentCount), decimal($0.amountMinor)]
        }
        return document([merchantSummaryHeader] + rows)
    }
}
