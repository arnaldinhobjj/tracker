@testable import SharedModels
import XCTest

final class BalancesWidgetSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testTheSnapshotListsTheCardsBalancesAndTotal() {
        let summary = BalancesSummary(balances: [
            AccountBalance(accountID: "a", connectionID: "c", name: "Current account", providerName: "Monzo", kind: .account,
                           currentMinor: 120_000, updatedAt: now),
            AccountBalance(accountID: "v", connectionID: "c", name: "Visa", providerName: "Monzo", kind: .card,
                           currentMinor: 20_000, updatedAt: now),
        ], totalMinor: 100_000, currency: "GBP", otherCurrencyCount: 0, trend: [], changeMinor: nil, updatedAt: now)

        let snapshot = BalancesWidgetSnapshot(summary)
        XCTAssertEqual(snapshot.accounts.map(\.name), ["Current account", "Visa"])
        XCTAssertEqual(snapshot.accounts.map(\.kind), [.account, .card])
        XCTAssertEqual(snapshot.totalMinor, 100_000)
        XCTAssertEqual(snapshot.updatedAt, now)
        XCTAssertEqual(snapshot.shown(1).map(\.id), ["a"])
        XCTAssertTrue(BalancesWidgetSnapshot(.empty).isEmpty)
    }

    func testTheStoreWritesOnlyChangesAndDeletes() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = BalancesWidgetStore(fileURL: folder.appendingPathComponent(BalancesWidgetStore.fileName))
        XCTAssertNil(store.load())
        XCTAssertTrue(store.saveIfChanged(.placeholder))
        XCTAssertFalse(store.saveIfChanged(.placeholder), "Unchanged: no write, no reload")
        XCTAssertEqual(store.load(), .placeholder)
        XCTAssertTrue(store.delete())
        XCTAssertFalse(store.delete())
        XCTAssertNil(store.load())
    }
}
