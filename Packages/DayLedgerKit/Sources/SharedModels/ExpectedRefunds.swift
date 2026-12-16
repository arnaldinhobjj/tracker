import Foundation

/// Payments the user is waiting to get money back for ("Waiting for a refund" on a payment's
/// page), optionally only part of it. A refund from the same merchant, of at most the amount
/// expected, within `window` of the payment marks it received. Kept on this device in the app's
/// defaults under `storageKey`.
public struct ExpectedRefunds: Codable, Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        /// The payment's id.
        public var id: String
        public var merchant: String
        public var paymentMinor: Int
        /// What's expected back. Nil: the whole payment.
        public var expectedMinor: Int?
        public var paymentDate: Date
        /// When the user said they're waiting (the reminder counts from here).
        public var markedAt: Date
        /// When a matching refund came in. Nil while still waiting.
        public var receivedAt: Date?
        /// The refund that matched.
        public var refundID: String?
        /// The payment's `LargePaymentAlertService` key, so a reminder can open it.
        public var paymentKey: String

        public init(id: String, merchant: String, paymentMinor: Int, expectedMinor: Int?, paymentDate: Date,
                    markedAt: Date, receivedAt: Date? = nil, refundID: String? = nil, paymentKey: String) {
            self.id = id
            self.merchant = merchant
            self.paymentMinor = paymentMinor
            self.expectedMinor = expectedMinor
            self.paymentDate = paymentDate
            self.markedAt = markedAt
            self.receivedAt = receivedAt
            self.refundID = refundID
            self.paymentKey = paymentKey
        }

        /// What's owed back.
        public var owedMinor: Int { expectedMinor ?? paymentMinor }
        public var isReceived: Bool { receivedAt != nil }
    }

    /// By payment id.
    public var items: [String: Item]

    public init(items: [String: Item] = [:]) {
        self.items = items
    }

    public static let storageKey = "refunds.expected"
    /// How long after the payment a refund is looked for.
    public static let window: TimeInterval = 60 * 86_400
    /// The one reminder comes this long after the payment is marked.
    public static let reminderDelay: TimeInterval = 14 * 86_400
    /// Received refunds are kept this long (for the payment's page), then forgotten.
    public static let keepReceived: TimeInterval = 90 * 86_400

    public static func load(from defaults: UserDefaults) -> ExpectedRefunds {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ExpectedRefunds.self, from: data) else { return ExpectedRefunds() }
        return decoded
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storageKey)
    }

    public func item(for paymentID: String) -> Item? { items[paymentID] }

    /// Starts waiting for money back for `payment` (money out only). `expectedMinor` nil, zero or
    /// more than the payment: the whole payment. Returns the item, or nil for money in.
    @discardableResult
    public mutating func expect(_ payment: BankTransaction, expectedMinor: Int?, paymentKey: String, now: Date) -> Item? {
        guard payment.direction == .debit, payment.amountMinor > 0 else { return nil }
        let expected = expectedMinor.flatMap { $0 > 0 && $0 < payment.amountMinor ? $0 : nil }
        let item = Item(id: payment.id, merchant: payment.merchant, paymentMinor: payment.amountMinor, expectedMinor: expected,
                        paymentDate: payment.timestamp, markedAt: items[payment.id]?.markedAt ?? now, paymentKey: paymentKey)
        items[payment.id] = item
        return item
    }

    /// Stops waiting (or forgets a received refund).
    public mutating func remove(paymentID: String) {
        items[paymentID] = nil
    }

    /// Still waiting, oldest payment first.
    public var outstanding: [Item] {
        items.values.filter { !$0.isReceived }.sorted { ($0.paymentDate, $0.id) < ($1.paymentDate, $1.id) }
    }

    public var outstandingMinor: Int { outstanding.reduce(0) { $0 + $1.owedMinor } }

    /// The earliest date a matching refund could be on, for fetching transactions to match.
    public var earliestPaymentDate: Date? { outstanding.map(\.paymentDate).min() }

    /// Marks as received each payment a refund in `transactions` matches: money in from the same
    /// merchant (by its identity words), after the payment and within `window` of it, of at most
    /// what's owed. Each refund settles one payment, oldest first. Returns the newly received.
    /// Received refunds older than `keepReceived` are forgotten.
    @discardableResult
    public mutating func match(_ transactions: [BankTransaction], now: Date) -> [Item] {
        let used = Set(items.values.compactMap(\.refundID))
        var available = transactions
            .filter { $0.direction == .credit && $0.amountMinor > 0 && !used.contains($0.id) }
            .sorted { ($0.timestamp, $0.id) < ($1.timestamp, $1.id) }
        var received: [Item] = []
        for item in outstanding {
            let merchant = MerchantRenames.key(for: item.merchant)
            guard let index = available.firstIndex(where: { refund in
                refund.timestamp >= item.paymentDate
                    && refund.timestamp <= item.paymentDate.addingTimeInterval(Self.window)
                    && refund.amountMinor <= item.owedMinor
                    && MerchantRenames.key(for: refund.merchant) == merchant
            }) else { continue }
            let refund = available.remove(at: index)
            var done = item
            done.receivedAt = refund.timestamp
            done.refundID = refund.id
            items[item.id] = done
            received.append(done)
        }
        for item in items.values where (item.receivedAt.map { now.timeIntervalSince($0) > Self.keepReceived }) ?? false {
            items[item.id] = nil
        }
        return received
    }

    /// When the reminder for `item` is due.
    public static func reminderDate(for item: Item) -> Date {
        item.markedAt.addingTimeInterval(reminderDelay)
    }
}
