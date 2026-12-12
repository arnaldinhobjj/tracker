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
    /// What the bank reports as balances for a given "now". Nil: the mock current account's.
    private let balances: (@Sendable (BankConnection, Date) -> [AccountBalance])?

    public init(connected: Bool = true, now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
        let connection = BankConnection(id: "mock", providerName: "Mock Bank", providerID: "mock", connectedAt: now())
        self.connection = connection
        transactions = nil
        balances = nil
        self.connected = connected ? [connection] : []
    }

    /// A connected bank called `providerName` that returns `transactions(now)`.
    public init(providerName: String, connectionID: String, now: @escaping @Sendable () -> Date = Date.init,
                balances: (@Sendable (BankConnection, Date) -> [AccountBalance])? = nil,
                transactions: @escaping @Sendable (Date) -> [BankTransaction]) {
        self.now = now
        let connection = BankConnection(id: connectionID, providerName: providerName, providerID: connectionID, connectedAt: now())
        self.connection = connection
        self.transactions = transactions
        self.balances = balances ?? { _, _ in [] }
        connected = [connection]
    }

    /// The made-up bank behind "Try with sample data": months of `SampleData` history. Only ever
    /// used with in-memory storage, apart from the user's real data.
    public static func sampleData(now: @escaping @Sendable () -> Date = Date.init) -> MockBankService {
        MockBankService(providerName: "Sample Bank", connectionID: "sample", now: now,
                        balances: { MockBankService.sampleBalances(connection: $0, at: $1) }) { SampleData.transactions(asOf: $0) }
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

    public func fetchBalances() async -> BankBalancesResult {
        guard !connections().isEmpty else { return BankBalancesResult() }
        let at = now()
        let fetched = balances.map { $0(connection, at) } ?? Self.mockBalances(connection: connection, at: at)
        return BankBalancesResult(balances: fetched, refreshedConnectionIDs: [connection.id])
    }

    public func disconnect(connectionID: String) async {
        lock.withLock { connected.removeAll { $0.id == connectionID } }
    }

    public func disconnectAll() async {
        lock.withLock { connected.removeAll() }
    }

    /// The mock bank's current account: £1,234.56.
    public static func mockBalances(connection: BankConnection, at date: Date) -> [AccountBalance] {
        [AccountBalance(accountID: "mock-current", connectionID: connection.id, name: "Current account",
                        providerName: connection.providerName, kind: .account, currentMinor: 123_456,
                        availableMinor: 123_456, updatedAt: date)]
    }

    /// Sample data's made-up accounts: a current account, savings and a credit card.
    public static func sampleBalances(connection: BankConnection, at date: Date) -> [AccountBalance] {
        [
            AccountBalance(accountID: "sample-current", connectionID: connection.id, name: "Current account",
                           providerName: connection.providerName, kind: .account, currentMinor: 184_217,
                           availableMinor: 184_217, updatedAt: date),
            AccountBalance(accountID: "sample-savings", connectionID: connection.id, name: "Easy access saver",
                           providerName: connection.providerName, kind: .account, currentMinor: 425_000, updatedAt: date),
            AccountBalance(accountID: "sample-card", connectionID: connection.id, name: "Credit card",
                           providerName: connection.providerName, kind: .card, currentMinor: 31_240,
                           creditLimitMinor: 300_000, updatedAt: date),
        ]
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
