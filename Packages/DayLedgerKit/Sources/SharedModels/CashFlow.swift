import Foundation

/// One month of money in against money out.
public struct CashFlowMonth: Hashable, Sendable, Identifiable {
    /// The first moment of the month.
    public var month: Date
    /// Income credits (salary, benefits…). Refunds and transfers aren't income.
    public var inMinor: Int
    /// Net spending, as everywhere else: transfers between your own accounts and payments left
    /// out of spending don't count, refunds are taken off.
    public var outMinor: Int
    /// The month is still going (the current month).
    public var isUnderWay: Bool

    public var id: Date { month }

    /// What was left (negative when more went out than came in).
    public var leftMinor: Int { inMinor - outMinor }

    public init(month: Date, inMinor: Int, outMinor: Int, isUnderWay: Bool) {
        self.month = month
        self.inMinor = inMinor
        self.outMinor = outMinor
        self.isUnderWay = isUnderWay
    }
}

/// Money in, money out and what was left, month by month, with the averages.
public struct CashFlow: Hashable, Sendable {
    /// Oldest first. Months before DayLedger's first transaction are left out.
    public var months: [CashFlowMonth]

    public init(months: [CashFlowMonth]) {
        self.months = months
    }

    public static let empty = CashFlow(months: [])

    /// The finished months: the averages are worked out from these, so half a month doesn't drag
    /// them down.
    public var finishedMonths: [CashFlowMonth] { months.filter { !$0.isUnderWay } }

    /// Average money in per finished month; nil before a month has finished.
    public var averageInMinor: Int? { Self.average(finishedMonths.map(\.inMinor)) }
    /// Average money out per finished month.
    public var averageOutMinor: Int? { Self.average(finishedMonths.map(\.outMinor)) }
    /// Average left per finished month (negative when more went out on average).
    public var averageLeftMinor: Int? { Self.average(finishedMonths.map(\.leftMinor)) }

    /// What was left over all the months shown, the current one included.
    public var totalLeftMinor: Int { months.reduce(0) { $0 + $1.leftMinor } }

    /// The current month, while it's under way.
    public var currentMonth: CashFlowMonth? { months.last(where: \.isUnderWay) }

    /// The latest finished month.
    public var lastFinishedMonth: CashFlowMonth? { finishedMonths.last }

    /// Finished months where more went out than came in.
    public var monthsShort: Int { finishedMonths.filter { $0.leftMinor < 0 }.count }

    /// Whether there's anything to show: some money in or out in any month.
    public var hasActivity: Bool { months.contains { $0.inMinor != 0 || $0.outMinor != 0 } }

    private static func average(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }
}

public enum CashFlowCalculator {
    /// How many months the card and its page cover, the current one included.
    public static let months = 12

    /// The `count` months ending with the one containing `now` (oldest first), from
    /// `transactions` (which should cover them all). Months that end before `earliest`
    /// (DayLedger's first transaction) are left out, so a new user doesn't see a run of empty
    /// months.
    public static func cashFlow(transactions: [BankTransaction], earliest: Date?, now: Date,
                                count: Int = months, calendar: Calendar = .current) -> CashFlow {
        guard count > 0,
              let current = calendar.dateInterval(of: .month, for: now) else { return .empty }
        var starts: [Date] = []
        var start = current.start
        for _ in 0..<count {
            starts.insert(start, at: 0)
            guard let previous = calendar.date(byAdding: .month, value: -1, to: start) else { break }
            start = previous
        }
        var byMonth: [Date: [BankTransaction]] = [:]
        let first = starts[0]
        for transaction in transactions where transaction.timestamp >= first && transaction.timestamp < current.end {
            guard let month = calendar.dateInterval(of: .month, for: transaction.timestamp)?.start else { continue }
            byMonth[month, default: []].append(transaction)
        }
        let months = starts.compactMap { start -> CashFlowMonth? in
            guard let interval = calendar.dateInterval(of: .month, for: start) else { return nil }
            if let earliest, interval.end <= earliest { return nil }
            if earliest == nil, byMonth[start] == nil { return nil }
            let money = SpendingInsights.moneyInAndOut(byMonth[start] ?? [])
            return CashFlowMonth(month: start, inMinor: money.inMinor, outMinor: money.outMinor,
                                 isUnderWay: start == current.start)
        }
        return CashFlow(months: months)
    }

    /// The first moment of the oldest month `cashFlow` looks at, for fetching transactions.
    public static func windowStart(now: Date, count: Int = months, calendar: Calendar = .current) -> Date {
        let current = calendar.dateInterval(of: .month, for: now)?.start ?? now
        return calendar.date(byAdding: .month, value: -(max(count, 1) - 1), to: current) ?? current
    }
}
