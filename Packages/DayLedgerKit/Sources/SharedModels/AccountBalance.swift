import Foundation

/// Whether a balance belongs to a bank account or a credit card. A card's balance is what is owed
/// on it, so it counts against the total.
public enum BalanceAccountKind: String, Codable, Hashable, Sendable {
    case account
    case card
}

/// The latest balance of one bank account or card, as the bank reported it.
public struct AccountBalance: Codable, Hashable, Identifiable, Sendable {
    public var id: String { accountID }
    public let accountID: String
    /// The bank connection the account came through; its balances go when the bank is disconnected.
    public let connectionID: String
    /// "Current account", "Visa" and so on, as the bank names it.
    public let name: String
    /// The bank's name, "Monzo".
    public let providerName: String
    public let kind: BalanceAccountKind
    /// ISO 4217, e.g. "GBP".
    public let currency: String
    /// The bank's current balance in minor units. For an account, money held (negative when
    /// overdrawn). For a card, what is owed on it (negative when the card is in credit).
    public let currentMinor: Int
    /// What can be spent now, when the bank says.
    public let availableMinor: Int?
    /// A card's credit limit, when the bank says.
    public let creditLimitMinor: Int?
    /// When the bank last worked the balance out (or when DayLedger fetched it).
    public let updatedAt: Date

    public init(accountID: String, connectionID: String, name: String, providerName: String, kind: BalanceAccountKind,
                currency: String = "GBP", currentMinor: Int, availableMinor: Int? = nil, creditLimitMinor: Int? = nil,
                updatedAt: Date) {
        self.accountID = accountID
        self.connectionID = connectionID
        self.name = name
        self.providerName = providerName
        self.kind = kind
        self.currency = currency
        self.currentMinor = currentMinor
        self.availableMinor = availableMinor
        self.creditLimitMinor = creditLimitMinor
        self.updatedAt = updatedAt
    }

    /// What the account adds to the total: the balance of an account, minus what is owed on a card.
    public var netMinor: Int { kind == .card ? -currentMinor : currentMinor }

    /// Signed minor units from an API's decimal amount: -12.5 -> -1250.
    public static func minorUnits(fromMajor amount: Double) -> Int {
        let minor = MoneyFormatting.minorUnits(fromMajor: amount)
        return amount < 0 ? -minor : minor
    }
}

/// One point of the trend: the total of every account on a day.
public struct BalancePoint: Hashable, Identifiable, Sendable {
    public var id: Date { day }
    /// Start of the day.
    public let day: Date
    public let totalMinor: Int

    public init(day: Date, totalMinor: Int) {
        self.day = day
        self.totalMinor = totalMinor
    }
}

/// What the Balances card shows.
public struct BalancesSummary: Equatable, Sendable {
    /// Accounts first, then cards; largest first within each.
    public let balances: [AccountBalance]
    /// Accounts minus what is owed on cards, in `currency`.
    public let totalMinor: Int
    public let currency: String
    /// Accounts in other currencies, left out of the total (they can't be added up without a rate).
    public let otherCurrencyCount: Int
    /// The total for each of the last `BalanceHistory.trendDays` days DayLedger has a balance for.
    public let trend: [BalancePoint]
    /// Change since the first day of the trend. Nil with fewer than two days.
    public let changeMinor: Int?
    /// Most recent `updatedAt` among the balances.
    public let updatedAt: Date?

    public var isEmpty: Bool { balances.isEmpty }

    public static let empty = BalancesSummary(balances: [], totalMinor: 0, currency: "GBP", otherCurrencyCount: 0,
                                              trend: [], changeMinor: nil, updatedAt: nil)

    public init(balances: [AccountBalance], totalMinor: Int, currency: String, otherCurrencyCount: Int,
                trend: [BalancePoint], changeMinor: Int?, updatedAt: Date?) {
        self.balances = balances
        self.totalMinor = totalMinor
        self.currency = currency
        self.otherCurrencyCount = otherCurrencyCount
        self.trend = trend
        self.changeMinor = changeMinor
        self.updatedAt = updatedAt
    }
}

/// The latest balance of each account and a daily history, kept on this iPhone only.
///
/// The history holds, for each day a balance was fetched, the last balance seen that day for each
/// account. A day's total adds up every account's latest balance on or before that day, so a day
/// without a fetch carries the day before forward.
public struct BalanceHistory: Codable, Equatable, Sendable {
    /// Days the trend covers.
    public static let trendDays = 90
    /// Days of history kept. A little more than the trend, so its first day has a value to carry.
    public static let keptDays = 120

    public struct Day: Codable, Equatable, Sendable {
        /// Start of the day.
        public var day: Date
        /// Account id -> `netMinor` at the day's last fetch.
        public var netMinor: [String: Int]
    }

    /// Account id -> latest balance.
    public private(set) var latest: [String: AccountBalance] = [:]
    /// Oldest first.
    public private(set) var days: [Day] = []

    public init() {}

    /// Records a fetch. Accounts of `refreshedConnectionIDs` that the bank no longer returns are
    /// dropped, as are connections not in `connectedIDs` (disconnected banks). History older than
    /// `keptDays` goes.
    public mutating func record(_ balances: [AccountBalance], refreshedConnectionIDs: Set<String>,
                                connectedIDs: Set<String>, now: Date, calendar: Calendar = .current) {
        latest = latest.filter { connectedIDs.contains($0.value.connectionID) && !refreshedConnectionIDs.contains($0.value.connectionID) }
        for balance in balances where connectedIDs.contains(balance.connectionID) {
            latest[balance.accountID] = balance
        }
        let kept = Set(latest.keys)

        let today = calendar.startOfDay(for: now)
        var entry = days.last?.day == today ? days.removeLast() : Day(day: today, netMinor: [:])
        for balance in balances where kept.contains(balance.accountID) {
            entry.netMinor[balance.accountID] = balance.netMinor
        }
        days.append(entry)

        // Days older than `keptDays` go, but their last balance of each account is folded into a
        // day at the cutoff, so a bank that hasn't answered for a long time still counts in the
        // trend, as it does in the total.
        let cutoff = calendar.date(byAdding: .day, value: -Self.keptDays, to: today) ?? today
        var carried: [String: Int] = [:]
        var trimmed: [Day] = []
        for var day in days {
            day.netMinor = day.netMinor.filter { kept.contains($0.key) }
            if day.day < cutoff {
                carried.merge(day.netMinor) { _, newer in newer }
                continue
            }
            if !carried.isEmpty {
                if day.day == cutoff {
                    day.netMinor.merge(carried) { current, _ in current }
                } else {
                    trimmed.append(Day(day: cutoff, netMinor: carried))
                }
                carried = [:]
            }
            if !day.netMinor.isEmpty { trimmed.append(day) }
        }
        if !carried.isEmpty { trimmed.append(Day(day: cutoff, netMinor: carried)) }
        days = trimmed
    }

    /// Forgets every balance (sample data left, bank disconnected and so on).
    public mutating func removeAll() {
        latest = [:]
        days = []
    }

    /// The card's figures for the banks still connected, in the currency most of them use (GBP
    /// when tied).
    public func summary(connectedIDs: Set<String>, now: Date, calendar: Calendar = .current) -> BalancesSummary {
        let shown = latest.values.filter { connectedIDs.contains($0.connectionID) }
        guard !shown.isEmpty else { return .empty }
        let currency = Self.mainCurrency(of: shown)
        let counted = shown.filter { $0.currency == currency }
        let countedIDs = Set(counted.map(\.accountID))
        let sorted = shown.sorted { a, b in
            if a.kind != b.kind { return a.kind == .account }
            if a.netMinor != b.netMinor { return abs(a.netMinor) > abs(b.netMinor) }
            return a.name < b.name
        }
        let trend = trend(accountIDs: countedIDs, now: now, calendar: calendar)
        let change = trend.count >= 2 ? trend[trend.count - 1].totalMinor - trend[0].totalMinor : nil
        return BalancesSummary(
            balances: sorted,
            totalMinor: counted.reduce(0) { $0 + $1.netMinor },
            currency: currency,
            otherCurrencyCount: shown.count - counted.count,
            trend: trend,
            changeMinor: change,
            updatedAt: shown.map(\.updatedAt).max()
        )
    }

    /// One point per day with a fetch in the last `trendDays` days (today included), each the
    /// total of `accountIDs` carried forward from earlier days.
    func trend(accountIDs: Set<String>, now: Date, calendar: Calendar) -> [BalancePoint] {
        let today = calendar.startOfDay(for: now)
        let first = calendar.date(byAdding: .day, value: -(Self.trendDays - 1), to: today) ?? today
        var carried: [String: Int] = [:]
        var points: [BalancePoint] = []
        for day in days where day.day <= today {
            for (id, value) in day.netMinor where accountIDs.contains(id) {
                carried[id] = value
            }
            guard day.day >= first, !carried.isEmpty else { continue }
            points.append(BalancePoint(day: day.day, totalMinor: carried.values.reduce(0, +)))
        }
        return points
    }

    static func mainCurrency(of balances: [AccountBalance]) -> String {
        let counts = Dictionary(grouping: balances, by: \.currency).mapValues(\.count)
        return counts.max { a, b in
            if a.value != b.value { return a.value < b.value }
            // Ties: GBP first, then alphabetical.
            if a.key == "GBP" || b.key == "GBP" { return b.key == "GBP" }
            return a.key > b.key
        }?.key ?? "GBP"
    }
}
