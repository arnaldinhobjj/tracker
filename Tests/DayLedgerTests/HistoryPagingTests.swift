import SharedModels
import XCTest
@testable import DayLedger

/// All transactions reads the last three months first and older months as the user nears the end,
/// while a search still covers the whole history.
@MainActor
final class HistoryPagingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_422_400)

    private func tx(_ id: String, daysAgo: Int) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop \(id)", rawDescription: "SHOP", amountMinor: 500,
                        direction: .debit, bankCategory: "PURCHASE", category: .shopping,
                        timestamp: now.addingTimeInterval(TimeInterval(-daysAgo * 86_400)), hasTime: true, isPending: false)
    }

    private func makeModel(_ transactions: [BankTransaction]) throws -> HistoryViewModel {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply(transactions, refreshedAccountIDs: [])
        let defaults = UserDefaults(suiteName: "HistoryPagingTests.\(UUID().uuidString)")!
        return HistoryViewModel(repository: repository, recentStore: RecentSearchStore(defaults: defaults),
                                reviewSkips: ReviewSkipStore(defaults: defaults), now: { [now] in now })
    }

    private func shown(_ model: HistoryViewModel) -> [String] { model.days.flatMap(\.transactions).map(\.id) }

    func testTheFirstPageIsTheLastThreeMonthsAndMoreLoadsOlder() throws {
        let model = try makeModel([tx("recent", daysAgo: 5), tx("two-months", daysAgo: 60), tx("old", daysAgo: 120),
                                   tx("older", daysAgo: 400)])
        model.reload()
        XCTAssertEqual(shown(model), ["recent", "two-months"])
        XCTAssertTrue(model.hasMore)

        model.loadMore()
        XCTAssertEqual(shown(model), ["recent", "two-months", "old"])
        XCTAssertTrue(model.hasMore)

        // Months with nothing in them are skipped until something older shows.
        model.loadMore()
        XCTAssertEqual(shown(model), ["recent", "two-months", "old", "older"])
        XCTAssertFalse(model.hasMore)

        // Coming back to the screen keeps what was loaded.
        model.reload()
        XCTAssertEqual(shown(model).count, 4)
    }

    func testASearchCoversTheWholeHistory() throws {
        let model = try makeModel([tx("recent", daysAgo: 5), tx("older", daysAgo: 400)])
        model.reload()
        XCTAssertEqual(shown(model), ["recent"])

        model.search = "Shop older"
        XCTAssertEqual(shown(model), ["older"])
        XCTAssertFalse(model.hasMore)
    }

    func testWithNothingRecentTheListStartsAtTheOlderPayments() throws {
        let model = try makeModel([tx("old", daysAgo: 200)])
        model.reload()
        XCTAssertEqual(shown(model), ["old"])
        XCTAssertFalse(model.hasMore)
    }
}
