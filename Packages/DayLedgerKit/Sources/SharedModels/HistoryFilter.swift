import Foundation

/// An amount band offered as a filter chip in the history. Bounds are in minor units (pence);
/// the lower bound is included and the upper one is not, so every amount is in exactly one band.
public enum HistoryAmountRange: String, CaseIterable, Codable, Sendable, Hashable {
    case under10
    case from10To50
    case from50To100
    case over100

    /// The smallest amount in the band.
    public var lowerBoundMinor: Int {
        switch self {
        case .under10: return 0
        case .from10To50: return 1_000
        case .from50To100: return 5_000
        case .over100: return 10_000
        }
    }

    /// The first amount above the band. Nil: no upper limit.
    public var upperBoundMinor: Int? {
        switch self {
        case .under10: return 1_000
        case .from10To50: return 5_000
        case .from50To100: return 10_000
        case .over100: return nil
        }
    }

    public var displayName: String {
        switch self {
        case .under10: return String(localized: "Under £10")
        case .from10To50: return String(localized: "£10 to £50")
        case .from50To100: return String(localized: "£50 to £100")
        case .over100: return String(localized: "£100 or more")
        }
    }

    /// Money in or out: the size of the amount is what counts.
    public func contains(amountMinor: Int) -> Bool {
        guard amountMinor >= lowerBoundMinor else { return false }
        guard let upperBoundMinor else { return true }
        return amountMinor < upperBoundMinor
    }
}

/// A period offered as a filter chip in the history.
public enum HistoryDateRange: String, CaseIterable, Codable, Sendable, Hashable {
    case last7Days
    case thisMonth
    case lastMonth
    case last90Days
    case thisYear

    public var displayName: String {
        switch self {
        case .last7Days: return String(localized: "Last 7 days")
        case .thisMonth: return String(localized: "This month")
        case .lastMonth: return String(localized: "Last month")
        case .last90Days: return String(localized: "Last 90 days")
        case .thisYear: return String(localized: "This year")
        }
    }

    /// The period as whole days: `start` is included, `end` is not. "Last 7 days" is today and
    /// the six days before it; periods that run up to now end at the start of tomorrow.
    public func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        func start(of component: Calendar.Component) -> Date {
            calendar.dateInterval(of: component, for: now)?.start ?? today
        }
        switch self {
        case .last7Days:
            return DateInterval(start: calendar.date(byAdding: .day, value: -6, to: today) ?? today, end: tomorrow)
        case .last90Days:
            return DateInterval(start: calendar.date(byAdding: .day, value: -89, to: today) ?? today, end: tomorrow)
        case .thisMonth:
            return DateInterval(start: start(of: .month), end: tomorrow)
        case .lastMonth:
            let thisMonth = start(of: .month)
            return DateInterval(start: calendar.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth, end: thisMonth)
        case .thisYear:
            return DateInterval(start: start(of: .year), end: tomorrow)
        }
    }

    public func contains(_ date: Date, now: Date, calendar: Calendar = .current) -> Bool {
        let interval = interval(now: now, calendar: calendar)
        return date >= interval.start && date < interval.end
    }
}

/// The filter chips chosen in the history: a category, an amount band, a period and a tag from
/// the notes. A transaction is shown when it passes every chip that is set.
public struct HistoryFilter: Equatable, Sendable {
    public var category: SpendCategory?
    public var amount: HistoryAmountRange?
    public var dates: HistoryDateRange?
    /// Only payments whose note holds this tag.
    public var tag: TransactionTag?

    public init(category: SpendCategory? = nil, amount: HistoryAmountRange? = nil, dates: HistoryDateRange? = nil,
                tag: TransactionTag? = nil) {
        self.category = category
        self.amount = amount
        self.dates = dates
        self.tag = tag
    }

    /// At least one chip is set.
    public var isActive: Bool { activeCount > 0 }

    /// How many chips are set.
    public var activeCount: Int {
        (category == nil ? 0 : 1) + (amount == nil ? 0 : 1) + (dates == nil ? 0 : 1) + (tag == nil ? 0 : 1)
    }

    public func matches(_ transaction: BankTransaction, now: Date, calendar: Calendar = .current) -> Bool {
        if let category, transaction.category != category { return false }
        if let amount, !amount.contains(amountMinor: transaction.amountMinor) { return false }
        if let dates, !dates.contains(transaction.timestamp, now: now, calendar: calendar) { return false }
        if let tag, !TransactionTags.transaction(transaction, has: tag) { return false }
        return true
    }

    /// The transactions that pass, in the order given.
    public func apply(to transactions: [BankTransaction], now: Date, calendar: Calendar = .current) -> [BankTransaction] {
        guard isActive else { return transactions }
        return transactions.filter { matches($0, now: now, calendar: calendar) }
    }
}

/// The last few history searches, newest first, offered again under the search field.
public struct RecentSearches: Equatable, Sendable {
    /// How many are kept.
    public static let limit = 8

    public private(set) var terms: [String]

    /// Cleans up a stored list (trims, drops blanks and repeats, keeps the newest `limit`).
    public init(_ terms: [String] = []) {
        self.terms = []
        for term in terms.reversed() { add(term) }
    }

    public var isEmpty: Bool { terms.isEmpty }

    /// Puts a search at the top. Searching for the same thing again (whatever its case or
    /// accents) moves it up rather than listing it twice. Blank text is ignored.
    public mutating func add(_ search: String) {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        terms.removeAll { Self.isSame($0, term) }
        terms.insert(term, at: 0)
        if terms.count > Self.limit { terms.removeLast(terms.count - Self.limit) }
    }

    public mutating func remove(_ search: String) {
        terms.removeAll { Self.isSame($0, search) }
    }

    public mutating func removeAll() {
        terms = []
    }

    private static func isSame(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
}
