import Foundation

/// Which payments are worth a second look at their category: recent ones DayLedger sorted by
/// itself, and older ones it couldn't sort ("Other"). A payment leaves the queue once the user
/// confirms or changes its category (it then has a category of the user's own), or skips it.
public enum CategoryReviewQueue {
    /// Why a payment is in the queue.
    public enum Reason: Equatable, Sendable {
        /// DayLedger couldn't tell what it was for.
        case unsorted
        /// It arrived in the last couple of weeks and nobody has looked at its category.
        case new
    }

    /// A payment counts as new for this many days, today included.
    public static let newPaymentDays = 14
    /// Unsorted payments are offered for this many days, today included.
    public static let unsortedPaymentDays = 90
    /// The most payments offered in one go.
    public static let limit = 50

    /// The earliest moment a payment can have and still be offered: fetch from here.
    public static func earliestDate(now: Date, calendar: Calendar = .current) -> Date {
        start(daysBack: max(newPaymentDays, unsortedPaymentDays), now: now, calendar: calendar)
    }

    /// Nil: the payment doesn't need a look. Only money out is offered, and never transfers
    /// (moving your own money isn't spending), anything whose category the user already chose,
    /// or anything they skipped.
    public static func reason(for transaction: BankTransaction, skippedIDs: Set<String> = [], now: Date,
                              calendar: Calendar = .current) -> Reason? {
        guard transaction.direction == .debit, transaction.category != .transfer,
              transaction.userCategory == nil, !skippedIDs.contains(transaction.id),
              transaction.timestamp < tomorrow(now: now, calendar: calendar) else { return nil }
        if transaction.category == .other {
            return transaction.timestamp >= start(daysBack: unsortedPaymentDays, now: now, calendar: calendar) ? .unsorted : nil
        }
        return transaction.timestamp >= start(daysBack: newPaymentDays, now: now, calendar: calendar) ? .new : nil
    }

    /// The payments to review, newest first, at most `limit`.
    public static func queue(from transactions: [BankTransaction], skippedIDs: Set<String> = [], now: Date,
                             calendar: Calendar = .current, limit: Int = CategoryReviewQueue.limit) -> [BankTransaction] {
        let waiting = transactions
            .filter { reason(for: $0, skippedIDs: skippedIDs, now: now, calendar: calendar) != nil }
            // The id settles ties, so the order is the same every time.
            .sorted { ($0.timestamp, $0.id) > ($1.timestamp, $1.id) }
        return Array(waiting.prefix(max(0, limit)))
    }

    /// The start of the day `daysBack - 1` days before today.
    private static func start(daysBack: Int, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(daysBack - 1), to: today) ?? today
    }

    private static func tomorrow(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1, to: today) ?? now
    }
}

/// The stack of payments being reviewed: the one on top, how many are left and how far along
/// the review is.
public struct CategoryReviewDeck: Equatable, Sendable {
    /// Still to review; the first is on top.
    public private(set) var remaining: [BankTransaction]
    /// How many the review started with.
    public private(set) var total: Int

    public init(_ transactions: [BankTransaction] = []) {
        remaining = transactions
        total = transactions.count
    }

    /// The payment on top of the stack.
    public var current: BankTransaction? { remaining.first }
    /// The one under it.
    public var next: BankTransaction? { remaining.count > 1 ? remaining[1] : nil }
    public var isFinished: Bool { remaining.isEmpty }
    /// How many are done (confirmed, changed or skipped).
    public var doneCount: Int { total - remaining.count }
    /// The top payment's place in the review, counting from 1. Nil when finished.
    public var position: Int? { remaining.isEmpty ? nil : doneCount + 1 }
    /// From 0 to 1; 1 for an empty review.
    public var progress: Double { total == 0 ? 1 : Double(doneCount) / Double(total) }

    /// The other payments in the stack from the top one's merchant ("Pure Gym" and "pure  gym"
    /// are the same merchant).
    public var othersFromCurrentMerchant: [BankTransaction] {
        guard let current else { return [] }
        let key = Self.merchantKey(current.merchant)
        guard !key.isEmpty else { return [] }
        return remaining.dropFirst().filter { Self.merchantKey($0.merchant) == key }
    }

    /// Takes these payments off the stack (they are done).
    public mutating func remove(ids: Set<String>) {
        remaining.removeAll { ids.contains($0.id) }
    }

    /// Puts payments back on top, in the order given (undoing the last step). Ones already in
    /// the stack aren't added twice.
    public mutating func putBack(_ transactions: [BankTransaction]) {
        let present = Set(remaining.map(\.id))
        let returning = transactions.filter { !present.contains($0.id) }
        remaining.insert(contentsOf: returning, at: 0)
        // Never more done than there are: a put-back payment may not have been counted.
        total = max(total, remaining.count)
    }

    static func merchantKey(_ merchant: String) -> String {
        merchant.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// The payments skipped in the category review, so they aren't offered again. Newest first;
/// only the latest `limit` are remembered (older ones have aged out of the queue by then).
public struct ReviewSkips: Equatable, Sendable {
    /// How many are kept.
    public static let limit = 500

    public private(set) var ids: [String]

    /// Cleans up a stored list (drops blanks and repeats, keeps the newest `limit`).
    public init(_ ids: [String] = []) {
        self.ids = []
        for id in ids.reversed() { add(id) }
    }

    public var isEmpty: Bool { ids.isEmpty }
    public var idSet: Set<String> { Set(ids) }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    public mutating func add(_ id: String) {
        guard !id.isEmpty else { return }
        ids.removeAll { $0 == id }
        ids.insert(id, at: 0)
        if ids.count > Self.limit { ids.removeLast(ids.count - Self.limit) }
    }

    public mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }
}
