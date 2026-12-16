import SharedModels
import XCTest
@testable import DayLedger

/// All transactions' Select mode: picks follow what is shown, and changing many payments goes
/// through the same repository calls as a payment's own page.
@MainActor
final class BulkEditTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""

    override func setUp() async throws {
        suiteName = "bulk-edit-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, daysAgo: Int = 0) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)), hasTime: true, isPending: false)
    }

    private func make() throws -> (HistoryViewModel, TransactionRepository, Box) {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.rules = MerchantCategoryRules(settings: AppSettings(defaults: defaults))
        try repository.apply([
            tx("1", "Tesco", 6_250, .shopping),
            tx("2", "Costa Coffee", 340, .coffee, daysAgo: 1),
            tx("3", "Tesco", 850, .shopping, daysAgo: 2),
            tx("4", "IKEA", 24_900, .home, daysAgo: 3),
        ], refreshedAccountIDs: [])
        let box = Box()
        let model = HistoryViewModel(repository: repository, recentStore: RecentSearchStore(defaults: defaults),
                                     reviewSkips: ReviewSkipStore(defaults: defaults),
                                     feedback: { box.events.append($0) })
        model.reload()
        return (model, repository, box)
    }

    @MainActor
    final class Box {
        var events: [FeedbackEvent] = []
        var changes = 0
    }

    func testSelectAllShownAndPicksFollowTheList() throws {
        let (model, _, _) = try make()
        model.isSelecting = true
        model.toggleSelectAllShown()
        XCTAssertEqual(model.selection.count, 4)
        XCTAssertTrue(model.allShownSelected)

        // A search hides two: they can't stay picked.
        model.search = "Tesco"
        XCTAssertEqual(model.selection.ids, ["1", "3"])
        XCTAssertTrue(model.allShownSelected)
        model.toggleSelectAllShown()
        XCTAssertTrue(model.selection.isEmpty)

        model.toggleSelection(of: "1")
        model.isSelecting = false
        XCTAssertTrue(model.selection.isEmpty, "Leaving Select mode clears the picks")
    }

    func testMovingPickedPaymentsToACategory() throws {
        let (model, repository, box) = try make()
        model.isSelecting = true
        model.toggleSelection(of: "1")
        model.toggleSelection(of: "2")
        model.setCategoryForSelection(.groceries, includingFuturePayments: false) { box.changes += 1 }

        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .groceries)
        XCTAssertEqual(repository.transaction(id: "2")?.userCategory, .groceries)
        XCTAssertNil(repository.transaction(id: "3")?.userCategory, "Not picked: unchanged")
        XCTAssertEqual(repository.transaction(id: "3")?.category, .shopping)
        XCTAssertEqual(repository.rules?.all, [], "No rule unless asked for")
        XCTAssertEqual(model.bulkSummary, "2 payments moved to Groceries")
        XCTAssertEqual(box.events, [.categoryChanged], "One tap for the lot")
        XCTAssertEqual(box.changes, 1)
        XCTAssertFalse(model.isSelecting)
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testFuturePaymentsFollowWhenAskedButOthersKeepTheirCategory() throws {
        let (model, repository, _) = try make()
        model.isSelecting = true
        model.toggleSelection(of: "1")
        model.toggleSelection(of: "2")
        model.setCategoryForSelection(.groceries, includingFuturePayments: true)

        XCTAssertEqual(repository.rules?.category(for: "Tesco"), .groceries)
        XCTAssertEqual(repository.rules?.category(for: "Costa Coffee"), .groceries)
        XCTAssertNil(repository.rules?.category(for: "IKEA"))
        XCTAssertEqual(repository.transaction(id: "3")?.category, .shopping,
                       "Tesco's other payment already there wasn't picked")
    }

    func testCountingPickedPaymentsInSpendingKeepsTheirNotes() throws {
        let (model, repository, box) = try make()
        try repository.setNote("Big shop", excludedFromSpending: false, forTransactionID: "1")
        model.reload()
        model.isSelecting = true
        model.toggleSelection(of: "1")
        model.toggleSelection(of: "4")
        model.setCountsAsSpendingForSelection(false) { box.changes += 1 }

        XCTAssertEqual(repository.transaction(id: "1")?.isExcludedFromSpending, true)
        XCTAssertEqual(repository.transaction(id: "1")?.note, "Big shop")
        XCTAssertEqual(repository.transaction(id: "4")?.isExcludedFromSpending, true)
        XCTAssertEqual(repository.transaction(id: "2")?.isExcludedFromSpending, false)
        XCTAssertEqual(model.bulkSummary, "2 payments left out of spending")
        XCTAssertEqual(box.changes, 1)

        model.isSelecting = true
        XCTAssertNil(model.bulkSummary, "Selecting again clears the last summary")
        model.toggleSelection(of: "4")
        model.setCountsAsSpendingForSelection(true)
        XCTAssertEqual(repository.transaction(id: "4")?.isExcludedFromSpending, false)
        XCTAssertEqual(model.bulkSummary, "1 payment counted in spending")
    }

    func testNothingPickedChangesNothing() throws {
        let (model, _, box) = try make()
        model.isSelecting = true
        model.setCategoryForSelection(.groceries, includingFuturePayments: true)
        model.setCountsAsSpendingForSelection(false)
        XCTAssertNil(model.bulkSummary)
        XCTAssertEqual(box.events, [])
        XCTAssertTrue(model.isSelecting)
    }
}
