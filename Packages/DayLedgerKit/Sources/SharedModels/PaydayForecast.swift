import Foundation

/// A rough idea of what will be left on payday: the balances now, plus regular income due before
/// pay comes in, minus the regular payments due before then, minus what everyday spending usually
/// comes to over that many days.
///
/// Everyday spending is a range, not one figure. When DayLedger's history is long enough, every
/// stretch of the same number of days in the last `historyDays` is added up (a sliding window),
/// and the range runs from the cheaper fifth of those stretches to the dearer fifth, with the
/// middle one as the likely figure. With a shorter history the range comes from the average day
/// and how much days vary. Regular payments are taken out of the everyday figures, so they are not
/// counted twice.
///
/// Nothing is counted twice: a regular payment (or income) that has already gone through, even as
/// pending, isn't expected again; spending already made today is taken off the usual spending
/// still to come; and pending payments are taken off the balance only when the bank's balance
/// doesn't include them yet. Transfers between the user's own accounts and one-off money in are
/// left out.
public struct PaydayForecast: Hashable, Sendable {
    /// A regular payment (or regular income) expected before payday.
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
    /// Regular income (other than the pay itself) expected before payday, soonest first.
    public let income: [Payment]
    /// Pending payments the bank's balance doesn't include yet, so they are taken off once here.
    public let pendingNotInBalanceMinor: Int
    /// Spending already made today (outside regular payments): already in the balance, so taken
    /// off the usual spending still to come.
    public let spentTodayMinor: Int
    /// What everyday spending usually comes to over `days` days (before today's is taken off).
    public let spendLowMinor: Int
    public let spendLikelyMinor: Int
    public let spendHighMinor: Int
    /// Days of history the everyday spending figures come from.
    public let historyDays: Int
    public let basis: Basis

    public init(payday: Date, days: Int, currency: String, startMinor: Int, balancesUpdatedAt: Date?, payments: [Payment],
                income: [Payment] = [], pendingNotInBalanceMinor: Int = 0, spentTodayMinor: Int = 0,
                spendLowMinor: Int, spendLikelyMinor: Int, spendHighMinor: Int, historyDays: Int, basis: Basis) {
        self.income = income
        self.pendingNotInBalanceMinor = pendingNotInBalanceMinor
        self.spentTodayMinor = spentTodayMinor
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
    public var incomeMinor: Int { income.reduce(0) { $0 + $1.amountMinor } }
    /// Everyday spending still to come before payday: the usual figures less what today has
    /// already seen.
    public var toSpendLowMinor: Int { max(0, spendLowMinor - spentTodayMinor) }
    public var toSpendLikelyMinor: Int { max(0, spendLikelyMinor - spentTodayMinor) }
    public var toSpendHighMinor: Int { max(0, spendHighMinor - spentTodayMinor) }
    /// What everyday spending usually comes to a day (the middle stretch over its days).
    public var perDayMinor: Int { days > 0 ? Int((Double(spendLikelyMinor) / Double(days)).rounded()) : 0 }
    /// The balances with the known money in and out before payday, before everyday spending:
    /// counted, not estimated.
    public var knownMinor: Int { startMinor - pendingNotInBalanceMinor - paymentsMinor + incomeMinor }
    /// Left on payday if spending runs high.
    public var lowMinor: Int { knownMinor - toSpendHighMinor }
    /// Left on payday at a usual rate of spending.
    public var likelyMinor: Int { knownMinor - toSpendLikelyMinor }
    /// Left on payday if spending runs low.
    public var highMinor: Int { knownMinor - toSpendLowMinor }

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
    /// A regular payment or income that went through up to this many days before its expected
    /// date (or is pending) counts as that occurrence: it isn't expected again.
    public static let earlyDays = 3
    /// The bank's balance leaves pending payments out when its current and available balances
    /// differ by their total, give or take this (£1).
    static let pendingMatchToleranceMinor = 100
    /// History read to find paydays, regular payments and income, and yearly renewals.
    public static let paydayHistoryDays = 130
    public static let regularHistoryDays = 400
    public static let yearlyHistoryDays = 760

    /// The forecast from the raw history (at least `yearlyHistoryDays` up to now): finds the
    /// payday, the regular payments (leaving out `hiddenPaymentIDs`, plus yearly ones renewing in
    /// the next 30 days) and regular income, then works it out with `make(balances:payments:…)`.
    public static func make(balances: BalancesSummary, history: [BankTransaction], hiddenPaymentIDs: Set<String>,
                            firstDay: Date?, now: Date, calendar: Calendar = .current) -> PaydayForecast? {
        guard !balances.isEmpty else { return nil }
        let today = calendar.startOfDay(for: now)
        func since(_ days: Int) -> [BankTransaction] {
            guard let start = calendar.date(byAdding: .day, value: -days, to: today) else { return [] }
            return history.filter { $0.timestamp >= start && $0.timestamp <= now }
        }
        let nextPayday = SpendingInsights.nextPayday(since(paydayHistoryDays), now: now, calendar: calendar)
        let regularHistory = since(regularHistoryDays)
        let regular = RecurringPaymentDetector.detect(in: regularHistory, now: now, calendar: calendar)
            .filter { !hiddenPaymentIDs.contains($0.id) }
        let yearly = RecurringPaymentDetector.detect(in: since(yearlyHistoryDays), now: now, calendar: calendar)
            .filter { !hiddenPaymentIDs.contains($0.id) }
        let payments = BillsCalendar.payments(regular, adding: RecurringPaymentDetector.yearlyRenewals(yearly, now: now, calendar: calendar))
        return make(balances: balances, payments: payments,
                    income: regularIncome(regularHistory, currency: balances.currency, now: now, calendar: calendar),
                    nextPayday: nextPayday, transactions: since(historyDays), firstDay: firstDay, now: now, calendar: calendar)
    }

    /// Money that comes in regularly (weekly, monthly or yearly), found the way regular payments
    /// are, other than the pay itself (whoever paid the latest payday-sized income). Only credits
    /// in `currency` count when it's given: a stream keeps no currency of its own.
    public static func regularIncome(_ transactions: [BankTransaction], currency: String? = nil, now: Date,
                                     calendar: Calendar = .current) -> [RecurringPayment] {
        let credits = transactions.filter { (transaction: BankTransaction) -> Bool in
            guard transaction.direction == .credit, transaction.category == .income,
                  !transaction.isExcludedFromSpending, !transaction.isPending else { return false }
            guard let currency else { return true }
            return transaction.currency == currency
        }
        let payer = credits.filter { $0.amountMinor >= SpendingInsights.paydayMinimumMinor && $0.timestamp <= now }
            .max { $0.timestamp < $1.timestamp }
            .map { RecurringPaymentDetector.merchantKey($0.merchant) }
        // The detector looks at money going out: hand it the credits as debits.
        let asDebits = credits.map { credit in
            var copy = credit
            copy.direction = .debit
            return copy
        }
        return RecurringPaymentDetector.detect(in: asDebits, now: now, calendar: calendar)
            .filter { RecurringPaymentDetector.merchantKey($0.merchant) != payer }
    }

    /// The forecast, or nil when there's nothing to go on: no balances, no expected payday (or
    /// it's today), or under `minimumHistoryDays` of history.
    ///
    /// - Parameters:
    ///   - balances: The Balances card's figures; its currency is the forecast's.
    ///   - payments: Regular payments (hidden ones already left out). One paid only in another
    ///     currency in `transactions` is skipped.
    ///   - nextPayday: When pay is most likely to come in.
    ///   - transactions: At least the `historyDays` before today, and today's up to `now`
    ///     (pending ones included).
    ///   - firstDay: When DayLedger's oldest transaction happened.
    ///   - income: Regular income other than the pay itself.
    public static func make(balances: BalancesSummary, payments: [RecurringPayment], income: [RecurringPayment] = [],
                            nextPayday: Date?, transactions: [BankTransaction], firstDay: Date?, now: Date,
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
        let spentToday = max(0, SpendingCalculator.netSpendMinor(transactions.filter {
            $0.timestamp >= today && $0.timestamp <= now && $0.currency == balances.currency
                && !regularKeys.contains(RecurringPaymentDetector.merchantKey($0.merchant))
        }))

        // Regular payments carry no currency: one whose recent payments were all in another
        // currency (a euro subscription, say) isn't taken off a balance in this one.
        var currenciesByMerchant: [String: Set<String>] = [:]
        for transaction in transactions where SpendingCalculator.isSpend(transaction) {
            currenciesByMerchant[RecurringPaymentDetector.merchantKey(transaction.merchant), default: []].insert(transaction.currency)
        }
        let spendKeys = Set(payments.compactMap { payment -> String? in
            let key = RecurringPaymentDetector.merchantKey(payment.merchant)
            if let seen = currenciesByMerchant[key], !seen.contains(balances.currency) { return nil }
            return key
        })
        let due = expected(payments.filter { spendKeys.contains(RecurringPaymentDetector.merchantKey($0.merchant)) },
                           arrived: transactions.filter { $0.direction == .debit && !$0.isExcludedFromSpending },
                           today: today, payday: payday, now: now, calendar: calendar)
        // The same for income: a stream only seen in another currency isn't added.
        var creditCurrencies: [String: Set<String>] = [:]
        for transaction in transactions where transaction.direction == .credit {
            creditCurrencies[RecurringPaymentDetector.merchantKey(transaction.merchant), default: []].insert(transaction.currency)
        }
        let income = income.filter { stream in
            guard let seen = creditCurrencies[RecurringPaymentDetector.merchantKey(stream.merchant)] else { return true }
            return seen.contains(balances.currency)
        }
        let incomeDue = expected(income, arrived: transactions.filter { $0.direction == .credit && $0.currency == balances.currency },
                                 today: today, payday: payday, now: now, calendar: calendar)

        return PaydayForecast(payday: payday, days: days, currency: balances.currency, startMinor: balances.totalMinor,
                              balancesUpdatedAt: balances.updatedAt, payments: due, income: incomeDue,
                              pendingNotInBalanceMinor: pendingNotInBalance(balances, transactions: transactions),
                              spentTodayMinor: spentToday,
                              spendLowMinor: spend.low, spendLikelyMinor: spend.likely, spendHighMinor: spend.high,
                              historyDays: covered, basis: spend.basis)
    }

    /// Each occurrence of `streams` from today up to the day before payday, soonest first. An
    /// occurrence is left out when a transaction from the same merchant, of a similar amount (the
    /// detector's own test, so two plans at one merchant stay apart), already went through (or is
    /// pending) between `earlyDays` before it and now: it has come early and is in the balance (or
    /// the pending payments) already. Each transaction stands for one occurrence of one stream only.
    static func expected(_ streams: [RecurringPayment], arrived: [BankTransaction], today: Date, payday: Date, now: Date,
                         calendar: Calendar) -> [Payment] {
        var pool: [String: [BankTransaction]] = [:]
        for transaction in arrived where transaction.timestamp <= now {
            pool[RecurringPaymentDetector.merchantKey(transaction.merchant), default: []].append(transaction)
        }
        var occurrences: [(stream: RecurringPayment, date: Date)] = []
        for stream in streams {
            for date in BillsCalendar.occurrences(of: stream, from: today, to: payday, calendar: calendar) {
                occurrences.append((stream, date))
            }
        }
        // Soonest first, so an early charge goes to the occurrence it's most likely for.
        occurrences.sort { $0.date != $1.date ? $0.date < $1.date : $0.stream.amountMinor > $1.stream.amountMinor }

        var result: [Payment] = []
        for (stream, date) in occurrences {
            let key = RecurringPaymentDetector.merchantKey(stream.merchant)
            let windowStart = calendar.date(byAdding: .day, value: -earlyDays, to: date) ?? date
            let candidates = (pool[key] ?? []).enumerated().filter { _, transaction in
                transaction.timestamp > stream.lastPaid && transaction.timestamp >= windowStart
                    && RecurringPaymentDetector.isSimilar(transaction.amountMinor, stream.amountMinor)
            }
            if let best = candidates.min(by: { abs($0.element.amountMinor - stream.amountMinor) < abs($1.element.amountMinor - stream.amountMinor) }) {
                pool[key]?.remove(at: best.offset)
                continue
            }
            result.append(Payment(merchant: stream.merchant, category: stream.category, amountMinor: stream.amountMinor, date: date))
        }
        return result.sorted { $0.date != $1.date ? $0.date < $1.date : $0.merchant < $1.merchant }
    }

    /// Pending payments that the bank's balance doesn't include yet. Banks differ: some take a
    /// pending payment off the current balance straight away, others only off the available
    /// balance until it settles. For each account (not card) whose current balance is above its
    /// available balance by the account's pending payments (give or take £1), those payments
    /// aren't in the current balance yet, so they're taken off here; otherwise they are already in it.
    static func pendingNotInBalance(_ balances: BalancesSummary, transactions: [BankTransaction]) -> Int {
        var total = 0
        for balance in balances.balances where balance.kind == .account && balance.currency == balances.currency {
            guard let available = balance.availableMinor else { continue }
            let pending = transactions.filter { $0.isPending && $0.accountID == balance.accountID && $0.currency == balance.currency }
            let pendingOut = pending.reduce(0) { $0 + ($1.direction == .debit ? $1.amountMinor : -$1.amountMinor) }
            guard pendingOut > 0 else { continue }
            if abs((balance.currentMinor - available) - pendingOut) <= pendingMatchToleranceMinor {
                total += pendingOut
            }
        }
        return total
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
