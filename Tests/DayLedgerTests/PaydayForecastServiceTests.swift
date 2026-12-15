import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class PaydayForecastServiceTests: XCTestCase {
    private let now = Date()

    private func balances(_ minor: Int) -> BalancesSummary {
        let account = AccountBalance(accountID: SampleData.accountID, connectionID: "sample", name: "Current account",
                                     providerName: "Sample Bank", kind: .account, currentMinor: minor, updatedAt: now)
        return BalancesSummary(balances: [account], totalMinor: minor, currency: "GBP", otherCurrencyCount: 0,
                               trend: [], changeMinor: nil, updatedAt: now)
    }

    private func makeService(balances: @escaping () -> BalancesSummary, store: PaydayWidgetStore?,
                             reloads: @escaping () -> Void) throws -> PaydayForecastService {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        // Months of history with a salary on the 25th: enough for a payday and spending figures.
        try repository.apply(SampleData.transactions(asOf: now), refreshedAccountIDs: [], now: now)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "PaydayForecastServiceTests.\(UUID().uuidString)")!)
        return PaydayForecastService(repository: repository, settings: settings, balances: balances, store: store,
                                     reloadWidget: reloads)
    }

    func testWorksOutTheForecastAndHandsTheWidgetItsRange() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("payday-\(UUID().uuidString).json")
        let store = PaydayWidgetStore(fileURL: url)
        defer { store.delete() }
        var reloads = 0
        let service = try makeService(balances: { self.balances(250_000) }, store: store) { reloads += 1 }

        await service.refresh(now: now)
        let forecast = try XCTUnwrap(service.forecast)
        let saved = try XCTUnwrap(store.load())
        XCTAssertEqual(saved.knownMinor, forecast.knownMinor)
        XCTAssertEqual(saved.likelyMinor, forecast.likelyMinor)
        XCTAssertEqual(saved.payday, forecast.payday)
        XCTAssertEqual(reloads, 1)

        await service.refresh(now: now.addingTimeInterval(60))
        XCTAssertEqual(reloads, 1, "Nothing changed for the widget, so it isn't reloaded again")

        service.clear()
        XCTAssertNil(service.forecast)
        XCTAssertNil(store.load())
        XCTAssertEqual(reloads, 2)
    }

    func testNoBalancesMeansNoForecast() async throws {
        var reloads = 0
        let service = try makeService(balances: { .empty }, store: nil) { reloads += 1 }
        await service.refresh(now: now)
        XCTAssertNil(service.forecast)
        XCTAssertEqual(reloads, 0, "No widget store (UI tests, sample data): nothing is written")
    }
}
