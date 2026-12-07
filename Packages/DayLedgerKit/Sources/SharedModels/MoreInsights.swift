import Foundation

/// Net spend with one merchant over a period.
public struct MerchantSpend: Hashable, Sendable, Identifiable {
    /// The merchant as the latest transaction names it.
    public var merchant: String
    public var amountMinor: Int
    public var paymentCount: Int

    public var id: String { merchant }

    public init(merchant: String, amountMinor: Int, paymentCount: Int) {
        self.merchant = merchant
        self.amountMinor = amountMinor
        self.paymentCount = paymentCount
    }
}

/// Average spend on one day of the week.
public struct WeekdaySpend: Hashable, Sendable, Identifiable {
    /// `Calendar` weekday: 1 is Sunday, 7 is Saturday.
    public var weekday: Int
    public var averageMinor: Int

    public var id: Int { weekday }

    public init(weekday: Int, averageMinor: Int) {
        self.weekday = weekday
        self.averageMinor = averageMinor
    }
}

/// Money coming in against money going out over a period.
public struct MoneyInAndOut: Hashable, Sendable {
    /// Income credits (salary, benefits…), not refunds or transfers.
    public var inMinor: Int
    /// Net spending, as everywhere else.
    public var outMinor: Int

    /// Left over (negative when more went out than came in).
    public var differenceMinor: Int { inMinor - outMinor }

    public init(inMinor: Int, outMinor: Int) {
        self.inMinor = inMinor
        self.outMinor = outMinor
    }
}

/// Spending over the calendar year so far, with the same stretch of last year.
public struct YearSoFar: Hashable, Sendable {
    public var year: Int
    public var totalMinor: Int
    public var byCategory: [CategorySpend]
    /// Last year from 1 January to the same day; nil when DayLedger has nothing from then.
    public var lastYearSameStretchMinor: Int?

    public init(year: Int, totalMinor: Int, byCategory: [CategorySpend], lastYearSameStretchMinor: Int?) {
        self.year = year
        self.totalMinor = totalMinor
        self.byCategory = byCategory
        self.lastYearSameStretchMinor = lastYearSameStretchMinor
    }
}

extension SpendingInsights {
    /// Where the money went, by merchant, largest first. "NETFLIX.COM" and "Netflix" count as one
    /// merchant; refunds reduce it; merchants that net to nothing or less are left out.
    public static func topMerchants(_ transactions: [BankTransaction], limit: Int = 5) -> [MerchantSpend] {
        struct Total { var name: String; var latest: Date; var amount: Int; var count: Int }
        var totals: [String: Total] = [:]
        for transaction in transactions {
            let isSpend = SpendingCalculator.isSpend(transaction)
            guard isSpend || SpendingCalculator.isRefund(transaction) else { continue }
            let key = RecurringPaymentDetector.merchantKey(transaction.merchant)
            var total = totals[key] ?? Total(name: transaction.merchant, latest: transaction.timestamp, amount: 0, count: 0)
            if transaction.timestamp > total.latest {
                total.name = transaction.merchant
                total.latest = transaction.timestamp
            }
            total.amount += isSpend ? transaction.amountMinor : -transaction.amountMinor
            if isSpend { total.count += 1 }
            totals[key] = total
        }
        return totals.values
            .filter { $0.amount > 0 }
            .sorted { $0.amount != $1.amount ? $0.amount > $1.amount : $0.name < $1.name }
            .prefix(max(0, limit))
            .map { MerchantSpend(merchant: $0.name, amountMinor: $0.amount, paymentCount: $0.count) }
    }

    /// The largest single payments counted in spending, largest first (the newest first on a tie).
    public static func biggestPurchases(_ transactions: [BankTransaction], limit: Int = 5) -> [BankTransaction] {
        Array(transactions
            .filter(SpendingCalculator.isSpend)
            .sorted { $0.amountMinor != $1.amountMinor ? $0.amountMinor > $1.amountMinor : $0.timestamp > $1.timestamp }
            .prefix(max(0, limit)))
    }

    /// Average net spend on each day of the week over the `weeks` weeks before `weekStart`,
    /// in the calendar's week order (Monday first in the UK). Days before `firstDay` (DayLedger's
    /// first transaction) aren't counted as spending nothing. Empty when no day can be counted.
    public static func weekdayAverages(_ transactions: [BankTransaction], weeks: Int, before weekStart: Date,
                                       since firstDay: Date?, calendar: Calendar = .current) -> [WeekdaySpend] {
        let end = calendar.startOfDay(for: weekStart)
        guard weeks > 0, let firstDay, let start = calendar.date(byAdding: .day, value: -7 * weeks, to: end) else { return [] }
        let countFrom = max(start, calendar.startOfDay(for: firstDay))
        var totals: [Int: Int] = [:]
        var dayCounts: [Int: Int] = [:]
        var day = countFrom
        while day < end {
            dayCounts[calendar.component(.weekday, from: day), default: 0] += 1
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        guard !dayCounts.isEmpty else { return [] }
        for transaction in transactions where transaction.timestamp >= countFrom && transaction.timestamp < end {
            let weekday = calendar.component(.weekday, from: transaction.timestamp)
            if SpendingCalculator.isSpend(transaction) {
                totals[weekday, default: 0] += transaction.amountMinor
            } else if SpendingCalculator.isRefund(transaction) {
                totals[weekday, default: 0] -= transaction.amountMinor
            }
        }
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return order.compactMap { weekday in
            guard let count = dayCounts[weekday], count > 0 else { return nil }
            let average = Double(totals[weekday] ?? 0) / Double(count)
            return WeekdaySpend(weekday: weekday, averageMinor: max(0, Int(average.rounded())))
        }
    }

    /// Income credits against net spending.
    public static func moneyInAndOut(_ transactions: [BankTransaction]) -> MoneyInAndOut {
        let income = transactions
            .filter { $0.direction == .credit && $0.category == .income && !$0.isExcludedFromSpending }
            .reduce(0) { $0 + $1.amountMinor }
        return MoneyInAndOut(inMinor: income, outMinor: SpendingCalculator.netSpendMinor(transactions))
    }

    /// The calendar year containing `now`, from 1 January up to `now`, and last year to the same
    /// point. `lastYear` holds last year's transactions (at least up to the same day);
    /// `hasDataFromLastYear` says whether DayLedger has any history from then.
    public static func yearSoFar(thisYear: [BankTransaction], lastYear: [BankTransaction], hasDataFromLastYear: Bool,
                                 now: Date, calendar: Calendar = .current) -> YearSoFar {
        let year = calendar.component(.year, from: now)
        let start = calendar.dateInterval(of: .year, for: now)?.start ?? calendar.startOfDay(for: now)
        let current = thisYear.filter { $0.timestamp >= start && $0.timestamp <= now }
        var previous: Int?
        if hasDataFromLastYear,
           let lastStart = calendar.date(byAdding: .year, value: -1, to: start),
           let lastNow = calendar.date(byAdding: .year, value: -1, to: now) {
            previous = SpendingCalculator.netSpendMinor(lastYear.filter { $0.timestamp >= lastStart && $0.timestamp <= lastNow })
        }
        return YearSoFar(year: year, totalMinor: SpendingCalculator.netSpendMinor(current),
                         byCategory: byCategory(current), lastYearSameStretchMinor: previous)
    }
}

extension SpendingCalculator {
    /// The part of `transactions`' net spending still pending (zero or more).
    public static func pendingSpendMinor(_ transactions: [BankTransaction]) -> Int {
        max(0, netSpendMinor(transactions.filter(\.isPending)))
    }
}

extension BudgetCalculator {
    /// How far a budget is from an even pace through the month: positive when more has gone than
    /// the share of the month that's passed would allow ("ahead of pace"), negative when less.
    /// Nil outside the month, once over the budget, or when within £1 of the pace.
    public static func paceDifferenceMinor(_ status: BudgetStatus, month: DateInterval, now: Date) -> Int? {
        guard month.duration > 0, now > month.start, now < month.end, status.limitMinor > 0,
              status.spentMinor <= status.limitMinor else { return nil }
        let fraction = now.timeIntervalSince(month.start) / month.duration
        let expected = Int((Double(status.limitMinor) * fraction).rounded())
        let difference = max(0, status.spentMinor) - expected
        return abs(difference) < 100 ? nil : difference
    }
}

/// Payments that may have been taken twice: the same merchant and amount, both counted in
/// spending and settled, within a day of each other. Only a hint: two coffees are two coffees.
public enum DuplicateChargeDetector {
    public static let window: TimeInterval = 24 * 60 * 60

    /// Others among `candidates` that look like a repeat of `transaction`, oldest first.
    public static func possibleDuplicates(of transaction: BankTransaction, among candidates: [BankTransaction]) -> [BankTransaction] {
        guard SpendingCalculator.isSpend(transaction), !transaction.isPending else { return [] }
        let key = RecurringPaymentDetector.merchantKey(transaction.merchant)
        return candidates
            .filter { other in
                other.id != transaction.id && !other.isPending && SpendingCalculator.isSpend(other)
                    && other.amountMinor == transaction.amountMinor
                    && abs(other.timestamp.timeIntervalSince(transaction.timestamp)) < window
                    && RecurringPaymentDetector.merchantKey(other.merchant) == key
            }
            .sorted { $0.timestamp < $1.timestamp }
    }
}
