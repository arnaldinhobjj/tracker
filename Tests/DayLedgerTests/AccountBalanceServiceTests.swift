import BankKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class AccountBalanceServiceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "AccountBalanceServiceTests.\(UUID().uuidString)")!
    }

    private func connection(_ id: String) -> BankConnection {
        BankConnection(id: id, providerName: id == "c1" ? "Monzo" : "Barclays", providerID: id, connectedAt: date(1))
    }

    private func balance(_ id: String, _ minor: Int, connection: String = "c1", kind: BalanceAccountKind = .account) -> AccountBalance {
        AccountBalance(accountID: id, connectionID: connection, name: id, providerName: "Monzo", kind: kind,
                       currentMinor: minor, updatedAt: date(1))
    }

    func testRefreshStoresTheBalancesAndTheirHistory() async {
        let bank = StubBank([connection("c1")])
        let defaults = makeDefaults()
        let service = AccountBalanceService(bank: bank, defaults: defaults, calendar: calendar, now: date(1))
        XCTAssertTrue(service.summary.isEmpty)

        bank.balances = [balance("current", 100_000), balance("card", 25_000, kind: .card)]
        await service.refresh(now: date(1))
        XCTAssertEqual(service.summary.totalMinor, 75_000)

        bank.balances = [balance("current", 110_000), balance("card", 25_000, kind: .card)]
        await service.refresh(now: date(2))
        XCTAssertEqual(service.summary.trend.map(\.totalMinor), [75_000, 85_000])
        XCTAssertEqual(service.summary.changeMinor, 10_000)

        // Read back from the defaults by a new instance (the next launch).
        let relaunched = AccountBalanceService(bank: bank, defaults: defaults, calendar: calendar, now: date(2))
        XCTAssertEqual(relaunched.summary, service.summary)
    }

    func testTheBalancesWidgetGetsBalancesOnlyWhileItIsOn() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = BalancesWidgetStore(fileURL: folder.appendingPathComponent(BalancesWidgetStore.fileName))
        let bank = StubBank([connection("c1")])
        bank.balances = [balance("current", 100_000)]
        let defaults = makeDefaults()
        let service = AccountBalanceService(bank: bank, defaults: defaults, calendar: calendar, now: date(1))
        var reloads = 0
        service.widgetStore = store
        service.reloadWidget = { reloads += 1 }

        await service.refresh(now: date(1))
        XCTAssertFalse(service.isWidgetEnabled, "Off by default")
        XCTAssertNil(store.load(), "Nothing written while it's off")

        service.setWidgetEnabled(true)
        XCTAssertEqual(store.load()?.accounts.map(\.id), ["current"])
        XCTAssertEqual(store.load()?.totalMinor, 100_000)
        XCTAssertEqual(reloads, 1)
        XCTAssertTrue(defaults.bool(forKey: BalancesWidgetStore.enabledKey), "Kept for next launch")

        bank.balances = [balance("current", 90_000)]
        await service.refresh(now: date(2))
        XCTAssertEqual(store.load()?.totalMinor, 90_000, "Updated after each fetch")
        XCTAssertEqual(reloads, 2)

        service.setWidgetEnabled(false)
        XCTAssertNil(store.load(), "Turning it off removes the balances")
        XCTAssertEqual(reloads, 3)
    }

    func testASyncSoonAfterTheLastFetchReusesItUnlessABankWasAdded() async {
        let bank = StubBank([connection("c1")])
        bank.balances = [balance("current", 100_000)]
        let service = AccountBalanceService(bank: bank, defaults: makeDefaults(), calendar: calendar, now: date(1))

        await service.refresh(now: date(1, 12, 0))
        await service.refresh(now: date(1, 12, 5))
        XCTAssertEqual(bank.balanceFetches, 1)

        // A new bank is fetched straight away.
        bank.connected.append(connection("c2"))
        bank.balances.append(balance("other", 5_000, connection: "c2"))
        await service.refresh(now: date(1, 12, 6))
        XCTAssertEqual(bank.balanceFetches, 2)
        XCTAssertEqual(service.summary.totalMinor, 105_000)

        await service.refresh(now: date(1, 12, 30))
        XCTAssertEqual(bank.balanceFetches, 3)
        await service.refresh(now: date(1, 12, 31), force: true)
        XCTAssertEqual(bank.balanceFetches, 4)
    }

    func testADisconnectedBankLeavesTheCard() async {
        let bank = StubBank([connection("c1"), connection("c2")])
        bank.balances = [balance("current", 100_000), balance("other", 5_000, connection: "c2")]
        let service = AccountBalanceService(bank: bank, defaults: makeDefaults(), calendar: calendar, now: date(1))
        await service.refresh(now: date(1))
        XCTAssertEqual(service.summary.totalMinor, 105_000)

        bank.connected.removeAll { $0.id == "c2" }
        service.reload(now: date(1))
        XCTAssertEqual(service.summary.totalMinor, 100_000)

        // With no bank at all, the history goes.
        bank.connected = []
        await service.refresh(now: date(2))
        XCTAssertTrue(service.summary.isEmpty)
        bank.connected = [connection("c1")]
        service.reload(now: date(2))
        XCTAssertTrue(service.summary.isEmpty, "Nothing is left to come back")
    }

    func testEveryBankSyncFetchesTheBalances() async {
        let bank = MockBankService(connected: true)
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        let defaults = makeDefaults()
        let sync = TransactionSyncService(bank: bank, repository: repository, defaults: defaults)
        let service = AccountBalanceService(bank: bank, defaults: defaults, calendar: calendar)
        sync.fetchBalances = { now in await service.refresh(now: now) }

        _ = await sync.sync()
        XCTAssertEqual(service.summary.totalMinor, 123_456)
        XCTAssertEqual(service.summary.balances.map(\.accountID), ["mock-current"])
    }

    func testSampleDataShowsMadeUpBalancesOnlyInItsOwnEnvironment() async {
        SampleDataMode.eraseSettings()
        let environment = SampleDataMode.makeEnvironment(configuration: AppConfiguration.fromBundle())
        defer { SampleDataMode.eraseSettings() }
        _ = await environment.transactionSync.sync()
        let service = AccountBalanceService.current
        XCTAssertEqual(service?.summary.totalMinor, 184_217 + 425_000 - 31_240)
        // Kept in sample data's own settings, which are erased on the way out.
        XCTAssertNotNil(environment.defaults.data(forKey: AccountBalanceService.storageKey))
        SampleDataMode.eraseSettings()
        XCTAssertNil(UserDefaults(suiteName: SampleDataMode.settingsSuite)?.data(forKey: AccountBalanceService.storageKey))
    }

    // MARK: Doubles

    private final class StubBank: BankService, @unchecked Sendable {
        var connected: [BankConnection]
        var balances: [AccountBalance] = []
        var balanceFetches = 0

        init(_ connected: [BankConnection]) { self.connected = connected }

        var isConfigured: Bool { true }
        func connections() -> [BankConnection] { connected }
        func makeAuthorizationRequest() throws -> BankAuthorizationRequest { throw BankError.notConfigured }
        func completeAuthorization(callbackURL: URL, request: BankAuthorizationRequest) async throws -> BankConnection {
            throw BankError.notConfigured
        }
        func fetchTransactions(since: Date, until: Date) async -> BankFetchResult { BankFetchResult() }
        func fetchBalances() async -> BankBalancesResult {
            balanceFetches += 1
            let ids = Set(connected.map(\.id))
            return BankBalancesResult(balances: balances.filter { ids.contains($0.connectionID) }, refreshedConnectionIDs: ids)
        }
        func disconnect(connectionID: String) async { connected.removeAll { $0.id == connectionID } }
        func disconnectAll() async { connected = [] }
    }
}
