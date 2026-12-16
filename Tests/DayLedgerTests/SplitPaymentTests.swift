import AccountKit
import SharedModels
import XCTest
@testable import DayLedger

/// Split payments: how they're stored, read as parts, kept or removed by bank updates, synced, and
/// what the split form accepts.
@MainActor
final class SplitPaymentTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_765_000_000)

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func bank(_ id: String = "acc:tx1", amount: Int = 3_000, pending: Bool = false,
                      category: SpendCategory = .groceries) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc", merchant: "Tesco", rawDescription: "TESCO STORES", amountMinor: amount, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: day, hasTime: true, isPending: pending)
    }

    private let twoParts = TransactionSplit(parts: [.init(amountMinor: 2_000, category: .groceries),
                                                    .init(amountMinor: 1_000, category: .home)])

    private func dayRange() -> (Date, Date) {
        let start = Calendar.current.startOfDay(for: day)
        return (start, start.addingTimeInterval(86_400))
    }

    // MARK: Saving

    func testASplitIsSavedAndMarkedForUpload() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        repository.markCloudSynced(ids: ["acc:tx1"], at: Date().addingTimeInterval(60))
        XCTAssertTrue(repository.cloudDirty().isEmpty)

        XCTAssertTrue(try repository.setSplit(twoParts, forTransactionID: "acc:tx1", now: Date().addingTimeInterval(120)))

        XCTAssertEqual(repository.split(forTransactionID: "acc:tx1"), twoParts)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["acc:tx1"], "Syncs like any other edit")
        XCTAssertFalse(try repository.setSplit(twoParts, forTransactionID: "acc:tx1"), "Nothing changed")
    }

    func testPartsThatDontAddUpAreRefused() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        let short = TransactionSplit(parts: [.init(amountMinor: 2_000, category: .groceries), .init(amountMinor: 900, category: .home)])

        XCTAssertFalse(try repository.setSplit(short, forTransactionID: "acc:tx1"))
        XCTAssertNil(repository.split(forTransactionID: "acc:tx1"))
    }

    func testPuttingAPaymentBackTogether() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        try repository.setSplit(nil, forTransactionID: "acc:tx1")

        XCTAssertNil(repository.split(forTransactionID: "acc:tx1"))
        XCTAssertEqual(repository.transactions(on: day).map(\.id), ["acc:tx1"])
    }

    // MARK: Reading

    func testEveryReadForSpendingSeesTheParts() throws {
        let repository = makeRepository()
        var coffee = bank("acc:tx2", amount: 450, category: .coffee)
        coffee.merchant = "Costa"
        try repository.apply([bank(), coffee], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")
        let (start, end) = dayRange()

        let payments = repository.transactions(from: start, to: end)
        XCTAssertEqual(Set(payments.map(\.id)), ["acc:tx1#1", "acc:tx1#2", "acc:tx2"])
        XCTAssertEqual(SpendingCalculator.netSpendMinor(payments), 3_450, "The total doesn't change")
        let byCategory = Dictionary(uniqueKeysWithValues: SpendingInsights.byCategory(payments).map { ($0.category, $0.amountMinor) })
        XCTAssertEqual(byCategory[.groceries], 2_000)
        XCTAssertEqual(byCategory[.home], 1_000)
        XCTAssertEqual(byCategory[.coffee], 450)

        XCTAssertEqual(Set(repository.history().map(\.id)), ["acc:tx1#1", "acc:tx1#2", "acc:tx2"])
        XCTAssertEqual(Set(repository.transactions(merchant: "Tesco", since: .distantPast).map(\.id)), ["acc:tx1#1", "acc:tx1#2"])
        XCTAssertEqual(Set(repository.allPayments().map(\.id)), ["acc:tx1#1", "acc:tx1#2", "acc:tx2"], "Exports")
        // Sync and imports still see the payment once.
        XCTAssertEqual(Set(repository.allStored().map(\.id)), ["acc:tx1", "acc:tx2"])
    }

    func testHistoryFindsAPartByItsOwnCategory() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        XCTAssertEqual(repository.history(category: .home).map(\.id), ["acc:tx1#2"])
        XCTAssertEqual(repository.history(category: .groceries).map(\.id), ["acc:tx1#1"])
        XCTAssertEqual(repository.history(matching: "home").map(\.id), ["acc:tx1#2"], "Search by category name")
        XCTAssertEqual(repository.history(matching: "Tesco").count, 2)
        XCTAssertEqual(repository.history(limit: 1).count, 1)
    }

    func testAPartOpensThePaymentItCameFrom() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        let part = try XCTUnwrap(repository.transaction(id: "acc:tx1#2"))
        XCTAssertEqual(part.amountMinor, 1_000)
        XCTAssertEqual(repository.parentTransaction(of: part).id, "acc:tx1")
        XCTAssertEqual(repository.parentTransaction(of: part).amountMinor, 3_000)
        XCTAssertEqual(repository.parentTransaction(of: bank()).id, "acc:tx1", "A payment opens itself")
        XCTAssertNil(repository.transaction(id: "acc:tx1#3"))

        let model = TransactionDetailModel(transaction: part, repository: repository, onChange: {})
        XCTAssertEqual(model.transaction.id, "acc:tx1", "The page shows the whole payment")
    }

    func testChangingAPartsCategoryChangesOnlyThatPart() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")
        let before = try XCTUnwrap(repository.transaction(id: "acc:tx1#2"))

        try repository.setUserCategory(.shopping, forTransactionIDs: ["acc:tx1#2"])
        XCTAssertEqual(repository.split(forTransactionID: "acc:tx1")?.parts.map(\.category), [.groceries, .shopping])
        XCTAssertEqual(repository.transaction(id: "acc:tx1")?.category, .groceries, "The payment's own category is left alone")

        try repository.restoreCategories(from: [before])
        XCTAssertEqual(repository.split(forTransactionID: "acc:tx1")?.parts.map(\.category), [.groceries, .home], "Undo")
    }

    // MARK: Bank updates

    func testABankUpdateKeepsTheSplitWhenTheAmountIsTheSame() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        var refreshed = bank()
        refreshed.rawDescription = "TESCO STORES 2345"
        try repository.apply([refreshed], refreshedAccountIDs: ["acc"])

        XCTAssertEqual(repository.split(forTransactionID: "acc:tx1"), twoParts)
        XCTAssertEqual(repository.transactions(on: day).count, 2)
    }

    func testABankUpdateWithANewAmountRemovesTheSplitAndSaysSo() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        try repository.apply([bank(amount: 3_250)], refreshedAccountIDs: ["acc"])

        let split = try XCTUnwrap(repository.split(forTransactionID: "acc:tx1"))
        XCTAssertTrue(split.parts.isEmpty)
        XCTAssertEqual(split.removedFromAmountMinor, 3_000, "The page says what changed")
        XCTAssertEqual(repository.transactions(on: day).map(\.id), ["acc:tx1"], "Counted whole again")
        XCTAssertEqual(SpendingCalculator.netSpendMinor(repository.transactions(on: day)), 3_250)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["acc:tx1"], "Other devices hear of it")

        // "OK" on the page dismisses the note; the payment can be split again.
        try repository.setSplit(nil, forTransactionID: "acc:tx1")
        XCTAssertNil(repository.split(forTransactionID: "acc:tx1"))
    }

    func testASettledPaymentKeepsThePendingOnesSplit() throws {
        let repository = makeRepository()
        try repository.apply([bank("acc:pending", pending: true)], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:pending")

        try repository.apply([bank("acc:settled")], refreshedAccountIDs: ["acc"])

        XCTAssertEqual(repository.split(forTransactionID: "acc:settled"), twoParts)
        XCTAssertEqual(Set(repository.transactions(on: day).map(\.id)), ["acc:settled#1", "acc:settled#2"])
    }

    func testEditingAManualPaymentsAmountRemovesItsSplit() throws {
        let repository = makeRepository()
        var cash = bank(ManualPayment.makeID())
        cash.accountID = ManualPayment.accountID
        try repository.saveManualPayment(cash)
        try repository.setSplit(twoParts, forTransactionID: cash.id)

        cash.amountMinor = 2_800
        try repository.saveManualPayment(cash)

        XCTAssertEqual(repository.split(forTransactionID: cash.id)?.removedFromAmountMinor, 3_000)
        XCTAssertEqual(repository.transactions(on: day).map(\.amountMinor), [2_800])
    }

    func testDuplicateChargesAreFoundOnWholePayments() throws {
        let repository = makeRepository()
        // Two real £30 charges, one of them split; and a £20 charge that only matches a part.
        try repository.apply([bank(), bank("acc:tx2"), bank("acc:tx3", amount: 2_000)], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")

        let split = TransactionDetailModel(transaction: bank(), repository: repository, onChange: {})
        XCTAssertEqual(split.possibleDuplicates.map(\.id), ["acc:tx2"])
        let twenty = TransactionDetailModel(transaction: bank("acc:tx3", amount: 2_000), repository: repository, onChange: {})
        XCTAssertTrue(twenty.possibleDuplicates.isEmpty, "A part isn't a charge")
    }

    func testAPartOfAManualPaymentEditsTheWholePayment() throws {
        let repository = makeRepository()
        var cash = bank(ManualPayment.makeID())
        cash.accountID = ManualPayment.accountID
        try repository.saveManualPayment(cash)
        try repository.setSplit(twoParts, forTransactionID: cash.id)
        let part = try XCTUnwrap(repository.transaction(id: TransactionSplit.partID(parentID: cash.id, number: 1)))

        // Saving a part's copy never adds a payment.
        try repository.saveManualPayment(part)
        XCTAssertEqual(repository.allStored().map(\.id), [cash.id])
        XCTAssertFalse(try repository.deleteManualPayment(id: part.id))
        XCTAssertEqual(repository.parentTransaction(of: part).id, cash.id, "What the page's Edit opens")
    }

    // MARK: Sync

    func testTheSplitTravelsInsideTheSyncRow() throws {
        let here = makeRepository()
        try here.apply([bank()], refreshedAccountIDs: [])
        try here.setSplit(twoParts, forTransactionID: "acc:tx1")
        let stored = try XCTUnwrap(here.allStored().first)
        let userID = UUID()
        let key = try XCTUnwrap(SyncKey(data: Data(repeating: 3, count: 32)))

        let row = try TransactionSyncRow(stored: stored.domain, userID: userID).withSplit(of: stored).sealing(with: key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["updated_at"] = ISO8601.string(from: Date().addingTimeInterval(60))
        let pulled = try JSONDecoder().decode(TransactionSyncRow.self, from: JSONSerialization.data(withJSONObject: json)).opening(with: key)

        let there = makeRepository()
        XCTAssertTrue(try there.applyRemote([pulled]))
        XCTAssertEqual(there.split(forTransactionID: "acc:tx1"), twoParts)
        XCTAssertEqual(Set(there.transactions(on: day).map(\.id)), ["acc:tx1#1", "acc:tx1#2"])
    }

    func testANewerCopyWithoutASplitPutsThePaymentBackTogether() throws {
        let repository = makeRepository()
        try repository.apply([bank()], refreshedAccountIDs: [])
        try repository.setSplit(twoParts, forTransactionID: "acc:tx1")
        repository.markCloudSynced(ids: ["acc:tx1"], at: Date().addingTimeInterval(60))

        // Unsplit on another device (or rewritten by a version before splits).
        var row = TransactionSyncRow(stored: bank(), userID: UUID())
        row.updatedAt = ISO8601.string(from: Date().addingTimeInterval(120))
        try repository.applyRemote([row])

        XCTAssertNil(repository.split(forTransactionID: "acc:tx1"))
    }

    // MARK: The form

    func testTheFormStartsWithTwoEvenPartsOrTheCurrentSplit() {
        let fresh = SplitPaymentDraft(transaction: bank(amount: 1_001), split: nil)
        XCTAssertEqual(fresh.parts.map(\.amountText), ["5.01", "5"])
        XCTAssertEqual(fresh.parts.map(\.category), [.groceries, .other])
        XCTAssertNotNil(fresh.split)

        let current = SplitPaymentDraft(transaction: bank(), split: twoParts)
        XCTAssertEqual(current.split, twoParts)
        XCTAssertEqual(current.parts.map(\.category), [.groceries, .home])
    }

    func testTheFormSavesOnlyWhenThePartsAddUp() {
        var draft = SplitPaymentDraft(transaction: bank(), split: nil)
        draft.parts[0].amountText = "25"
        XCTAssertNil(draft.split)
        XCTAssertEqual(draft.leftMinor, -1_000)
        XCTAssertEqual(draft.statusText, String(localized: "\(MoneyFormatting.string(minorUnits: 1_000)) more than the payment"))

        draft.parts[0].amountText = "abc"
        XCTAssertTrue(draft.parts[0].isAmountInvalid)
        XCTAssertNil(draft.split)

        draft.parts[0].amountText = "13,50"
        XCTAssertEqual(draft.leftMinor, 150)
        draft.addPart()
        XCTAssertEqual(draft.parts.last?.amountMinor, 150, "A new part takes what's left")
        XCTAssertEqual(draft.split?.parts.map(\.amountMinor), [1_350, 1_500, 150])
    }

    func testTheFormKeepsToTwoToFiveParts() {
        var draft = SplitPaymentDraft(transaction: bank(), split: nil)
        XCTAssertFalse(draft.canRemovePart)
        for _ in 0..<5 { draft.addPart() }
        XCTAssertEqual(draft.parts.count, 5)
        XCTAssertFalse(draft.canAddPart)
        draft.removePart(id: draft.parts[4].id)
        XCTAssertEqual(draft.parts.count, 4)
    }

    func testSplitEvenlyKeepsTheCategories() {
        var draft = SplitPaymentDraft(transaction: bank(amount: 1_000), split: nil)
        draft.addPart()
        draft.parts[2].category = .home
        draft.splitEvenly()
        XCTAssertEqual(draft.parts.map(\.amountMinor), [334, 333, 333])
        XCTAssertEqual(draft.parts.map(\.category), [.groceries, .other, .home])
        XCTAssertNotNil(draft.split)
    }
}
