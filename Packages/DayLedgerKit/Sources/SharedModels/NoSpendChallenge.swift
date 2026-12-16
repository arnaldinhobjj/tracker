import Foundation

/// A no-spend challenge: a few days the user means to spend nothing on, this weekend, the next
/// seven days or days they pick. Any payment that counts in spending on one of those days breaks
/// it, unless the user says that one doesn't count (a bill they'd already planned, a gift card).
///
/// One challenge at a time, kept on this iPhone in the app's defaults (`storageKey`).
public struct NoSpendChallenge: Codable, Equatable, Sendable {
    public static let storageKey = "challenge.noSpend"
    /// Days the user can pick at most.
    public static let maximumDays = 31

    /// The start of each day of the challenge, in order.
    public private(set) var days: [Date]
    /// Payments the user said don't count.
    public private(set) var ignoredPaymentIDs: Set<String>

    public init(days: [Date], calendar: Calendar = .current) {
        self.days = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted().prefix(Self.maximumDays).map { $0 }
        ignoredPaymentIDs = []
    }

    // MARK: Choosing days

    /// This weekend: Saturday and Sunday, or only Sunday on a Sunday. From Monday to Friday, the
    /// coming weekend.
    public static func thisWeekend(now: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today) // 1 Sunday ... 7 Saturday
        if weekday == 1 { return [today] }
        let saturday = calendar.date(byAdding: .day, value: 7 - weekday, to: today) ?? today
        let sunday = calendar.date(byAdding: .day, value: 1, to: saturday) ?? saturday
        return [saturday, sunday]
    }

    /// Today and the six days after it.
    public static func nextSevenDays(now: Date, calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    // MARK: Progress

    public enum State: Equatable, Sendable {
        /// The first day hasn't come yet.
        case upcoming(startsOn: Date)
        /// Under way and unbroken: days already past, and days still to go (today included).
        case running(done: Int, left: Int)
        /// A payment counted on one of the days. The ones that did, newest first.
        case broken(paymentIDs: [String])
        /// Every day passed with nothing spent.
        case completed(days: Int)
    }

    /// The payments that break the challenge: spending on one of its days, except those the user
    /// said don't count. Newest first.
    public func breakingPayments(_ payments: [BankTransaction], calendar: Calendar = .current) -> [BankTransaction] {
        let dayStarts = Set(days)
        return payments
            .filter { SpendingCalculator.isSpend($0) && !ignoredPaymentIDs.contains($0.id) }
            .filter { dayStarts.contains(calendar.startOfDay(for: $0.timestamp)) }
            .sorted { $0.timestamp > $1.timestamp }
    }

    public func state(payments: [BankTransaction], now: Date, calendar: Calendar = .current) -> State {
        let breaking = breakingPayments(payments, calendar: calendar)
        if !breaking.isEmpty { return .broken(paymentIDs: breaking.map(\.id)) }
        let today = calendar.startOfDay(for: now)
        guard let first = days.first else { return .completed(days: 0) }
        if first > today { return .upcoming(startsOn: first) }
        let done = days.filter { $0 < today }.count
        let left = days.count - done
        return left == 0 ? .completed(days: days.count) : .running(done: done, left: left)
    }

    /// The span payments are read for: from the first day to the end of the last.
    public func interval(calendar: Calendar = .current) -> DateInterval? {
        guard let first = days.first, let last = days.last,
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return nil }
        return DateInterval(start: first, end: end)
    }

    /// "That one doesn't count".
    public mutating func ignore(paymentID: String) {
        ignoredPaymentIDs.insert(paymentID)
    }

    // MARK: Storage

    public static func load(from defaults: UserDefaults) -> NoSpendChallenge? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(NoSpendChallenge.self, from: data)
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storageKey)
    }

    public static func clear(from defaults: UserDefaults) {
        defaults.removeObject(forKey: storageKey)
    }
}
