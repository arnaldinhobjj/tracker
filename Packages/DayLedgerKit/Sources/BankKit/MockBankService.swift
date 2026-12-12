import Foundation
import SharedModels

/// Deterministic fake bank for SwiftUI previews, UI tests and trying the app without credentials.
public final class MockBankService: BankService, @unchecked Sendable {
    private let lock = NSLock()
    private var connected: [BankConnection]
    private let now: @Sendable () -> Date
    private let connection: BankConnection
    /// What the bank returns for a given "now". Nil: the fixed mock day (`sampleTransactions`).
    private let transactions: (@Sendable (Date) -> [BankTransaction])?

    public init(connected: Bool = true, now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
        let connection = BankConnection(id: "mock", providerName: "Mock Bank", providerID: "mock", connectedAt: now())
        self.connection = connection
        transactions = nil
        self.connected = connected ? [connection] : []
    }

    /// A connected bank called `providerName` that returns `transactions(now)`.
    public init(providerName: String, connectionID: String, now: @escaping @Sendable () -> Date = Date.init,
                transactions: @escaping @Sendable (Date) -> [BankTransaction]) {
        self.now = now
        let connection = BankConnection(id: connectionID, providerName: providerName, providerID: connectionID, connectedAt: now())
        self.connection = connection
        self.transactions = transactions
        connected = [connection]
    }

    /// The made-up bank behind "Try with sample data": months of `SampleData` history. Only ever
    /// used with in-memory storage, apart from the user's real data.
    public static func sampleData(now: @escaping @Sendable () -> Date = Date.init) -> MockBankService {
        MockBankService(providerName: "Sample Bank", connectionID: "sample", now: now) { SampleData.transactions(asOf: $0) }
    }

    public var isConfigured: Bool { true }

    public func connections() -> [BankConnection] {
        lock.lock(); defer { lock.unlock() }
        return connected
    }

    public func makeAuthorizationRequest() throws -> BankAuthorizationRequest {
        BankAuthorizationRequest(url: URL(string: "https://example.com/mock-bank")!, callbackURLScheme: "dayledger", state: "mock")
    }

    public func completeAuthorization(callbackURL: URL, request: BankAuthorizationRequest) async throws -> BankConnection {
        lock.withLock { connected = [connection] }
        return connection
    }

    public func fetchTransactions(since: Date, until: Date) async -> BankFetchResult {
        guard !connections().isEmpty else { return BankFetchResult() }
        guard let transactions else {
            return BankFetchResult(transactions: Self.sampleTransactions(for: now()), refreshedAccountIDs: ["mock-current"])
        }
        let fetched = transactions(now())
        return BankFetchResult(transactions: fetched, refreshedAccountIDs: Set(fetched.map(\.accountID)))
    }

    public func disconnect(connectionID: String) async {
        lock.withLock { connected.removeAll { $0.id == connectionID } }
    }

    public func disconnectAll() async {
        lock.withLock { connected.removeAll() }
    }

    /// A realistic day of spending, relative to `day`.
    public static func sampleTransactions(for day: Date, calendar: Calendar = .current) -> [BankTransaction] {
        let start = calendar.startOfDay(for: day)
        func at(_ hour: Int, _ minute: Int, dayOffset: Int = 0) -> Date {
            let base = calendar.date(byAdding: .day, value: dayOffset, to: start)!
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: base)!
        }
        func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, _ date: Date,
                direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE", pending: Bool = false) -> BankTransaction {
            BankTransaction(id: "mock-current:\(id)", accountID: "mock-current", merchant: merchant,
                            rawDescription: merchant.uppercased(), amountMinor: pence, direction: direction,
                            bankCategory: bankCategory, category: category, timestamp: date, hasTime: true, isPending: pending)
        }
        return [
            tx("1", "Costa Coffee", 340, .coffee, at(9, 14)),
            tx("2", "TfL Travel", 280, .transport, at(8, 32)),
            tx("3", "Pret A Manger", 645, .eatingOut, at(12, 41)),
            tx("4", "Tesco Express", 1_287, .groceries, at(18, 5), pending: true),
            tx("5", "PureGym", 2_499, .health, at(7, 0, dayOffset: -1), bankCategory: "DIRECT_DEBIT"),
            tx("6", "Sainsbury's", 4_562, .groceries, at(10, 20, dayOffset: -2)),
        ]
    }
}
