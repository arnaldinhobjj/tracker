import Foundation

/// A rough idea of what will be left on payday: the balances now, minus the regular payments due
/// before pay comes in, minus what everyday spending usually comes to over that many days.
///
/// Everyday spending is a range, not one figure. When DayLedger's history is long enough, every
/// stretch of the same number of days in the last `historyDays` is added up (a sliding window),
/// and the range runs from the cheaper fifth of those stretches to the dearer fifth, with the
/// middle one as the likely figure. With a shorter history the range comes from the average day
/// and how much days vary. Regular payments are taken out of the everyday figures, so they are not
/// counted twice. Money coming in before payday (other than refunds) and transfers between the
/// user's own accounts are left out.
public struct PaydayForecast: Hashable, Sendable {
    /// A regular payment expected before payday.
    public struct Payment: Hashable, Identifiable, Sendable {
        public var id: String { "\(merchant)|\(date.timeIntervalSinceReferenceDate)" }
        public let merchant: String
        public let category: SpendCategory
        public let amountMinor: Int
        /// Start of the day it's expected.
        public let date: Date

        public init(merchant: String, category: SpendCategory, amountMinor: Int, date: Date) {
            self.merchant = merchant
            self.category = category
            self.amountMinor = amountMinor
            self.date = date
        }
    }

    /// How the everyday spending range was worked out.
    public enum Basis: Hashable, Sendable {
        /// From `count` stretches of `days` days in the history.
        case stretches(count: Int)
        /// From the average day and how much days vary (history too short for stretches).
        case dailyAverage
    }

    /// How payday looks.
    public enum Outlook: Hashable, Sendable {
        /// Even the low end stays above zero.
        case comfortable
        /// The likely figure stays above zero, but the low end doesn't.
        case tight
        /// The likely figure is below zero.
        case short
    }

    /// Start of the day pay is expected.
    public let payday: Date
    /// Days of spending to cover: today up to the day before payday.
    public let days: Int
    public let currency: String
    /// Accounts minus what's owed on cards, now.
    public let startMinor: Int
    /// When the bank last reported the balances.
    public let balancesUpdatedAt: Date?
    /// Soonest first.
    public let payments: [Payment]
    public let spendLowMinor: Int
    public let spendLikelyMinor: Int
    public let spendHighMinor: Int
    /// Days of history the everyday spending figures come from.
    public let historyDays: Int
    public let basis: Basis

    public init(payday: Date, days: Int, currency: String, startMinor: Int, balancesUpdatedAt: Date?, payments: [Payment],
                spendLowMinor: Int, spendLikelyMinor: Int, spendHighMinor: Int, historyDays: Int, basis: Basis) {
        self.payday = payday
        self.days = days
        self.currency = currency
        self.startMinor = startMinor
        self.balancesUpdatedAt = balancesUpdatedAt
        self.payments = payments
        self.spendLowMinor = spendLowMinor
        self.spendLikelyMinor = spendLikelyMinor
        self.spendHighMinor = spendHighMinor
        self.historyDays = historyDays
        self.basis = basis
    }

    public var paymentsMinor: Int { payments.reduce(0) { $0 + $1.amountMinor } }
    /// Left on payday if spending runs high.
    public var lowMinor: Int { startMinor - paymentsMinor - spendHighMinor }
    /// Left on payday at a usual rate of spending.
    public var likelyMinor: Int { startMinor - paymentsMinor - spendLikelyMinor }
    /// Left on payday if spending runs low.
    public var highMinor: Int { startMinor - paymentsMinor - spendLowMinor }

    public var outlook: Outlook {
        if likelyMinor < 0 { return .short }
        return lowMinor < 0 ? .tight : .comfortable
    }

    // MARK: - Working it out

    /// Days of spending history looked at.
    public static let historyDays = 90
    /// Less history than this and the forecast isn't shown: a week or two says too little.
    public static let minimumHistoryDays = 21
    /// Stretches needed before the range comes from them rather than the average day.
    public static let minimumStretches = 10
    /// The range runs from this share of stretches up to its mirror (20% to 80%).
    public static let lowShare = 0.2
    /// How many standard deviations either side of the likely figure the average-day range spans
    /// (about the middle 60%, to match the stretches' range).
    static let spreadZ = 0.84

    /// The forecast, or nil when there's nothing to go on: no balances, no expected payday (or
    /// it's today), or under `minimumHistoryDays` of history.
    ///
    /// - Parameters:
    ///   - balances: The Balances card's figures; its currency is the forecast's.
    ///   - payments: Regular payments (hidden ones already left out). One paid only in another
    ///     currency in `transactions` is skipped.
    ///   - nextPayday: When pay is most likely to come in.
    ///   - transactions: At least the `historyDays` before today; others are ignored.
    ///   - firstDay: When DayLedger's oldest transaction happened.
    public static func make(balances: BalancesSummary, payments: [RecurringPayment], nextPayday: Date?,
                            transactions: [BankTransaction], firstDay: Date?, now: Date,
                            calendar: Calendar = .current) -> PaydayForecast? {
        guard !balances.isEmpty, let nextPayday, let firstDay else { return nil }
        let today = calendar.startOfDay(for: now)
        let payday = calendar.startOfDay(for: nextPayday)
        guard let days = calendar.dateComponents([.day], from: today, to: payday).day, days >= 1 else { return nil }

        // Everyday spending history: whole days before today, back to `historyDays` or the first
        // transaction, whichever is later.
        guard let earliest = calendar.date(byAdding: .day, value: -historyDays, to: today) else { return nil }
        let start = max(earliest, calendar.startOfDay(for: firstDay))
        guard let covered = calendar.dateComponents([.day], from: start, to: today).day,
              covered >= minimumHistoryDays else { return nil }

        let regularKeys = Set(payments.map { RecurringPaymentDetector.merchantKey($0.merchant) })
        var daily = [Int](repeating: 0, count: covered)
        for transaction in transactions where transaction.timestamp >= start && transaction.timestamp < today
            && transaction.currency == balances.currency
            && !regularKeys.contains(RecurringPaymentDetector.merchantKey(transaction.merchant)) {
            guard let index = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: transaction.timestamp)).day,
                  daily.indices.contains(index) else { continue }
            daily[index] += SpendingCalculator.netSpendMinor([transaction])
        }

        let spend = spendRange(daily: daily, days: days)

        // Regular payments carry no currency: one whose recent payments were all in another
        // currency (a euro subscription, say) isn't taken off a balance in this one.
        var currenciesByMerchant: [String: Set<String>] = [:]
        for transaction in transactions where SpendingCalculator.isSpend(transaction) {
            currenciesByMerchant[RecurringPaymentDetector.merchantKey(transaction.merchant), default: []].insert(transaction.currency)
        }
        var due: [Payment] = []
        for payment in payments {
            if let seen = currenciesByMerchant[RecurringPaymentDetector.merchantKey(payment.merchant)],
               !seen.contains(balances.currency) { continue }
            for date in BillsCalendar.occurrences(of: payment, from: today, to: payday, calendar: calendar) {
                due.append(Payment(merchant: payment.merchant, category: payment.category, amountMinor: payment.amountMinor, date: date))
            }
        }
        due.sort { $0.date != $1.date ? $0.date < $1.date : $0.merchant < $1.merchant }

        return PaydayForecast(payday: payday, days: days, currency: balances.currency, startMinor: balances.totalMinor,
                              balancesUpdatedAt: balances.updatedAt, payments: due,
                              spendLowMinor: spend.low, spendLikelyMinor: spend.likely, spendHighMinor: spend.high,
                              historyDays: covered, basis: spend.basis)
    }

    /// Low, likely and high spending over `days` days, from each day's net spending (oldest first).
    static func spendRange(daily: [Int], days: Int) -> (low: Int, likely: Int, high: Int, basis: Basis) {
        let stretchCount = daily.count - days + 1
        if stretchCount >= minimumStretches {
            // Running sums make each stretch's total one subtraction.
            var running = [0]
            for value in daily { running.append(running[running.count - 1] + value) }
            let totals = (0..<stretchCount).map { max(0, running[$0 + days] - running[$0]) }.sorted()
            return (percentile(totals, lowShare), percentile(totals, 0.5), percentile(totals, 1 - lowShare),
                    .stretches(count: stretchCount))
        }
        let count = Double(daily.count)
        let mean = Double(daily.reduce(0, +)) / count
        let variance = daily.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / max(1, count - 1)
        let likely = max(0, mean * Double(days))
        let spread = spreadZ * variance.squareRoot() * Double(days).squareRoot()
        return (Int(max(0, likely - spread).rounded()), Int(likely.rounded()), Int((likely + spread).rounded()), .dailyAverage)
    }

    /// The value `share` of the way through `sorted` (linear between neighbours).
    static func percentile(_ sorted: [Int], _ share: Double) -> Int {
        guard let first = sorted.first else { return 0 }
        guard sorted.count > 1 else { return first }
        let position = share * Double(sorted.count - 1)
        let lower = Int(position.rounded(.down))
        let upper = min(lower + 1, sorted.count - 1)
        let fraction = position - Double(lower)
        return Int((Double(sorted[lower]) + (Double(sorted[upper]) - Double(sorted[lower])) * fraction).rounded())
    }
}
