import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class ReviewQueueTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName = ""
    private var changes = 0

    override func setUp() async throws {
        suiteName = "review-queue-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        changes = 0
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, daysAgo: Int = 0,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400) - Double(pence) / 1_000),
                        hasTime: true, isPending: false)
    }

    /// Newest first: 1 (Costa), 2 (Dentist, Other), 3 (Tesco), 4 (Dentist, Other, a month old).
    /// 5 is a sorted payment from a month ago and 6 is money in: neither is reviewed.
    private func makeRepository() throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.rules = MerchantCategoryRules(settings: AppSettings(defaults: defaults))
        try repository.apply([
            tx("1", "Costa Coffee", 320, .coffee),
            tx("2", "Smile Dental", 4_500, .other, daysAgo: 1),
            tx("3", "Tesco", 6_250, .groceries, daysAgo: 2),
            tx("4", "Smile Dental", 6_000, .other, daysAgo: 30),
            tx("5", "IKEA", 24_900, .home, daysAgo: 30),
            tx("6", "Employer", 200_000, .income, direction: .credit),
        ], refreshedAccountIDs: [])
        return repository
    }

    private func makeModel(_ repository: TransactionRepository) -> ReviewQueueModel {
        // Labelled: a trailing closure would be taken for `now`.
        let counted: @MainActor () -> Void = { [weak self] in self?.changes += 1 }
        return ReviewQueueModel(repository: repository, skips: ReviewSkipStore(defaults: defaults), onChange: counted)
    }

    private func ids(_ model: ReviewQueueModel) -> [String] {
        model.deck.remaining.map(\.id)
    }

    func testNewAndUnsortedPaymentsAreQueuedNewestFirst() throws {
        let model = makeModel(try makeRepository())
        XCTAssertEqual(ids(model), ["1", "2", "3", "4"])
        XCTAssertEqual(model.currentReason, .new)
        XCTAssertFalse(model.canUndo)
    }

    func testConfirmingMakesTheCategoryTheUsersOwn() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.confirm()

        XCTAssertEqual(ids(model), ["2", "3", "4"])
        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .coffee)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(model.currentReason, .unsorted)
        // It isn't offered again.
        XCTAssertEqual(ids(makeModel(repository)), ["2", "3", "4"])
    }

    func testChangingACategoryCoversTheMerchantsOtherPaymentsAndNewOnes() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.confirm()
        model.setCategory(.health)

        XCTAssertEqual(ids(model), ["3"], "Both dentist payments are done")
        XCTAssertEqual(repository.transaction(id: "2")?.category, .health)
        XCTAssertEqual(repository.transaction(id: "4")?.category, .health)
        XCTAssertEqual(repository.rules?.category(for: "Smile Dental"), .health)
        XCTAssertEqual(model.deck.doneCount, 3)
    }

    func testChangingOnlyThisPaymentLeavesTheOthersAndSetsNoRule() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.confirm()
        model.remembersMerchant = false
        model.setCategory(.health)

        XCTAssertEqual(ids(model), ["3", "4"])
        XCTAssertEqual(repository.transaction(id: "4")?.category, .other)
        XCTAssertNil(repository.transaction(id: "4")?.userCategory)
        XCTAssertNil(repository.rules?.category(for: "Smile Dental"))
    }

    func testPickingTheCategoryItAlreadyHasConfirmsIt() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.setCategory(.coffee)

        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .coffee)
        XCTAssertNil(repository.rules?.category(for: "Costa Coffee"), "Confirming sets no rule")
        XCTAssertEqual(ids(model), ["2", "3", "4"])
    }

    func testSkippedPaymentsStayAsTheyAreAndAreNotOfferedAgain() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.skip()

        XCTAssertEqual(ids(model), ["2", "3", "4"])
        XCTAssertNil(repository.transaction(id: "1")?.userCategory)
        XCTAssertEqual(changes, 0, "Nothing changed, so nothing to sync")
        XCTAssertEqual(ids(makeModel(repository)), ["2", "3", "4"])
        XCTAssertEqual(defaults.stringArray(forKey: ReviewSkipStore.key), ["1"])
    }

    func testUndoTakesBackASkip() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.skip()
        XCTAssertTrue(model.canUndo)
        model.undo()

        XCTAssertEqual(ids(model), ["1", "2", "3", "4"])
        XCTAssertFalse(model.canUndo)
        XCTAssertNil(defaults.stringArray(forKey: ReviewSkipStore.key))
    }

    func testUndoTakesBackAChangeItsOtherPaymentsAndItsRule() throws {
        let repository = try makeRepository()
        repository.rules?.set(.bills, for: "Smile Dental")
        let model = makeModel(repository)
        model.confirm()
        model.setCategory(.health)
        model.undo()

        XCTAssertEqual(ids(model), ["2", "4", "3"], "The payments come back on top")
        XCTAssertNil(repository.transaction(id: "2")?.userCategory)
        XCTAssertNil(repository.transaction(id: "4")?.userCategory)
        XCTAssertEqual(repository.rules?.category(for: "Smile Dental"), .bills, "The rule from before is back")
        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .coffee, "Only the last step is undone")
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(changes, 3)
    }

    func testUndoPutsBackTheCategoryThePaymentHad() throws {
        let repository = try makeRepository()
        // As the bank's own classification can sort it: not what the merchant's name alone gives.
        try repository.apply([tx("7", "Zzyzx Ltd", 900, .travel, daysAgo: 3)], refreshedAccountIDs: [])
        let model = makeModel(repository)
        XCTAssertEqual(model.deck.current?.id, "1")
        model.skip()
        model.skip()
        model.skip()
        XCTAssertEqual(model.deck.current?.id, "7")

        model.confirm()
        XCTAssertEqual(repository.transaction(id: "7")?.userCategory, .travel)
        model.undo()
        XCTAssertNil(repository.transaction(id: "7")?.userCategory)
        XCTAssertEqual(repository.transaction(id: "7")?.category, .travel, "Not sorted again from the name")

        model.remembersMerchant = false
        model.setCategory(.bills)
        XCTAssertEqual(repository.transaction(id: "7")?.category, .bills)
        model.undo()
        XCTAssertNil(repository.transaction(id: "7")?.userCategory)
        XCTAssertEqual(repository.transaction(id: "7")?.category, .travel)
        XCTAssertEqual(model.deck.current?.category, .travel)
    }

    func testFinishingLeavesNothingToReview() throws {
        let repository = try makeRepository()
        let model = makeModel(repository)
        model.confirm()
        model.setCategory(.health)
        model.skip()

        XCTAssertTrue(model.deck.isFinished)
        XCTAssertNil(model.currentReason)
        XCTAssertFalse(model.canRememberMerchant)
        // Nothing happens with an empty stack.
        model.confirm()
        model.skip()
        model.setCategory(.bills)
        XCTAssertEqual(model.deck.doneCount, 4)
    }

    // MARK: From the history

    private func makeHistory(_ repository: TransactionRepository) -> HistoryViewModel {
        let model = HistoryViewModel(repository: repository, recentStore: RecentSearchStore(defaults: defaults),
                                     reviewSkips: ReviewSkipStore(defaults: defaults))
        model.reload()
        return model
    }

    func testTheHistoryCountsWhatIsWaiting() throws {
        let repository = try makeRepository()
        let history = makeHistory(repository)
        XCTAssertEqual(history.reviewCount, 0, "Not counted until asked")
        history.reloadReviewCount()
        XCTAssertEqual(history.reviewCount, 4)

        let queue = history.makeReviewQueue()
        queue.confirm()
        queue.skip()
        history.reloadReviewCount()
        XCTAssertEqual(history.reviewCount, 2)

        // What the history was opened with hears about each change.
        let before = changes
        let listening = history.makeReviewQueue { [weak self] in self?.changes += 1 }
        listening.confirm()
        listening.skip()
        XCTAssertEqual(changes, before + 1)
    }

    // MARK: Custom ranges

    private func historyIDs(_ model: HistoryViewModel) -> [String] {
        model.days.flatMap(\.transactions).map(\.id)
    }

    func testACustomAmountRangeNarrowsTheListAndReplacesThePreset() throws {
        let history = makeHistory(try makeRepository())
        history.amountRange = .under10
        XCTAssertEqual(historyIDs(history), ["1"])

        history.customAmountRange = HistoryCustomAmountRange(minimumMinor: 4_500, maximumMinor: 6_250)
        XCTAssertNil(history.amountRange, "One amount filter at a time")
        XCTAssertEqual(Set(historyIDs(history)), ["2", "3", "4"], "Both ends are included")
        XCTAssertEqual(history.amountFilterName, "£45 to £62.50")
        XCTAssertTrue(history.hasActiveFilters)
        XCTAssertTrue(history.isFiltering)

        history.amountRange = .over100
        XCTAssertNil(history.customAmountRange)
        XCTAssertEqual(Set(historyIDs(history)), ["5", "6"])
        XCTAssertEqual(history.amountFilterName, HistoryAmountRange.over100.displayName)
    }

    func testACustomDateRangeNarrowsTheListAndReplacesThePreset() throws {
        let history = makeHistory(try makeRepository())
        history.dateRange = .last7Days
        XCTAssertEqual(Set(historyIDs(history)), ["1", "2", "3", "6"])

        let now = Date()
        history.customDateRange = HistoryCustomDateRange(from: now.addingTimeInterval(-31 * 86_400), to: now.addingTimeInterval(-29 * 86_400))
        XCTAssertNil(history.dateRange, "One date filter at a time")
        XCTAssertEqual(Set(historyIDs(history)), ["4", "5"])
        XCTAssertNotNil(history.dateFilterName)

        history.customAmountRange = HistoryCustomAmountRange(minimumMinor: 10_000, maximumMinor: nil)
        XCTAssertEqual(historyIDs(history), ["5"], "Every filter must pass")

        history.clearFilters()
        XCTAssertNil(history.customAmountRange)
        XCTAssertNil(history.customDateRange)
        XCTAssertFalse(history.hasActiveFilters)
        XCTAssertEqual(historyIDs(history).count, 6)
    }
}
