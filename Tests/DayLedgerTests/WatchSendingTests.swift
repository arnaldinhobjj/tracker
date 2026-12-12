import BankKit
import SharedModels
import XCTest
@testable import DayLedger

/// The Apple Watch hears from the widget publisher only when there is a real widget store.
@MainActor
final class WatchSendingTests: XCTestCase {
    private func makeRepository(now: Date) throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let purchase = BankTransaction(id: "t1", accountID: "a", merchant: "Pret", rawDescription: "PRET", amountMinor: 645,
                                       direction: .debit, bankCategory: "PURCHASE", category: .eatingOut, timestamp: now,
                                       hasTime: true, isPending: false)
        try repository.apply([purchase], refreshedAccountIDs: [], now: now)
        return repository
    }

    private func makeStore() -> WidgetSnapshotStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString).json")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return WidgetSnapshotStore(fileURL: url)
    }

    func testPublishingSendsTheWatchTodaysFigures() throws {
        let now = Date()
        var sent: [WatchGlance?] = []
        let publisher = WidgetPublisher(store: makeStore(), repository: try makeRepository(now: now),
                                        bank: MockBankService(connected: true), reload: {},
                                        sendToWatch: { sent.append($0) })
        publisher.publish(now: now)

        XCTAssertEqual(sent.count, 1)
        let glance = try XCTUnwrap(sent.first ?? nil)
        XCTAssertEqual(glance.spentTodayMinor, 645)
        XCTAssertEqual(glance.day, Calendar.current.startOfDay(for: now))
        XCTAssertNil(glance.streak, "No budgets, no streak")

        // Unchanged figures still go to the sender, which skips what the watch already has.
        publisher.publish(now: now)
        XCTAssertEqual(sent.count, 2)
    }

    func testWithoutAWidgetStoreNothingReachesTheWatch() throws {
        // Sample data, UI tests and the developer account run without a store.
        let now = Date()
        var sent: [WatchGlance?] = []
        let publisher = WidgetPublisher(store: nil, repository: try makeRepository(now: now),
                                        bank: MockBankService(connected: true), reload: {},
                                        sendToWatch: { sent.append($0) })
        publisher.publish(now: now)
        publisher.clear()
        XCTAssertTrue(sent.isEmpty)
    }

    func testClearingTheWidgetClearsTheWatch() throws {
        let now = Date()
        var sent: [WatchGlance?] = []
        let publisher = WidgetPublisher(store: makeStore(), repository: try makeRepository(now: now),
                                        bank: MockBankService(connected: true), reload: {},
                                        sendToWatch: { sent.append($0) })
        publisher.clear()
        XCTAssertEqual(sent.count, 1)
        XCTAssertNil(sent.first ?? WatchGlance.placeholder)
    }
}
