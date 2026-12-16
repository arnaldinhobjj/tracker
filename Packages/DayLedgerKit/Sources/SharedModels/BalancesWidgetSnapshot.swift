import Foundation

/// What the balances widget shows: each account's balance and the total, from the Balances card.
/// Written to the App Group only while the user has turned the widget on in Settings
/// (`enabledKey`), and removed when they turn it off; never in sample data.
public struct BalancesWidgetSnapshot: Codable, Equatable, Sendable {
    public struct Account: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        /// "Current account", as the bank names it.
        public var name: String
        /// "Monzo".
        public var providerName: String
        public var kind: BalanceAccountKind
        public var currency: String
        /// Money held; for a card, what is owed on it.
        public var currentMinor: Int

        public init(id: String, name: String, providerName: String, kind: BalanceAccountKind, currency: String, currentMinor: Int) {
            self.id = id
            self.name = name
            self.providerName = providerName
            self.kind = kind
            self.currency = currency
            self.currentMinor = currentMinor
        }
    }

    /// Accounts first, then cards, as the card lists them.
    public var accounts: [Account]
    /// Accounts minus what is owed on cards.
    public var totalMinor: Int
    public var currency: String
    /// When the balances were last fetched.
    public var updatedAt: Date?

    public init(accounts: [Account], totalMinor: Int, currency: String, updatedAt: Date?) {
        self.accounts = accounts
        self.totalMinor = totalMinor
        self.currency = currency
        self.updatedAt = updatedAt
    }

    public init(_ summary: BalancesSummary) {
        self.init(accounts: summary.balances.map {
            Account(id: $0.accountID, name: $0.name, providerName: $0.providerName, kind: $0.kind, currency: $0.currency,
                    currentMinor: $0.currentMinor)
        }, totalMinor: summary.totalMinor, currency: summary.currency, updatedAt: summary.updatedAt)
    }

    public var isEmpty: Bool { accounts.isEmpty }

    /// The first `count` accounts, for a widget with room for only a few.
    public func shown(_ count: Int) -> [Account] { Array(accounts.prefix(count)) }

    public static let placeholder = BalancesWidgetSnapshot(accounts: [
        Account(id: "current", name: "Current account", providerName: "Bank", kind: .account, currency: "GBP", currentMinor: 123_456),
        Account(id: "savings", name: "Savings", providerName: "Bank", kind: .account, currency: "GBP", currentMinor: 250_000),
        Account(id: "card", name: "Credit card", providerName: "Bank", kind: .card, currency: "GBP", currentMinor: 31_200),
    ], totalMinor: 342_256, currency: "GBP", updatedAt: nil)
}

/// Reads and writes the balances widget's snapshot as JSON in the App Group.
public struct BalancesWidgetStore: Sendable {
    public static let widgetKind = "DayLedgerBalancesWidget"
    public static let fileName = "balances-widget.json"
    /// The Settings switch (in the app's defaults). Off unless the user turns it on.
    public static let enabledKey = "widgets.balances.enabled"
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Next to the spending widget's snapshot.
    public init(next snapshotStore: WidgetSnapshotStore) {
        self.init(fileURL: snapshotStore.fileURL.deletingLastPathComponent().appendingPathComponent(Self.fileName))
    }

    public init?(appGroupID: String, fileManager: FileManager = .default) {
        guard let snapshotStore = WidgetSnapshotStore(appGroupID: appGroupID, fileManager: fileManager) else { return nil }
        self.init(next: snapshotStore)
    }

    public func load() -> BalancesWidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(BalancesWidgetSnapshot.self, from: data)
    }

    /// Writes `snapshot` unless the stored one is the same. True when it was written.
    @discardableResult
    public func saveIfChanged(_ snapshot: BalancesWidgetSnapshot) -> Bool {
        if load() == snapshot { return false }
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        // Readable after first unlock, for the Lock Screen widget.
        return (try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    /// Removes the snapshot. True when there was one.
    @discardableResult
    public func delete() -> Bool {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return false }
        try? FileManager.default.removeItem(at: fileURL)
        return true
    }
}
