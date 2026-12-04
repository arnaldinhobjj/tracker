import AccountKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class HistoryAndCategoryTests: XCTestCase {
    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, _ category: SpendCategory, daysAgo: Int = 0,
                    pending: Bool = false, account: String = "a") -> BankTransaction {
        BankTransaction(id: id, accountID: account, merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: Date().addingTimeInterval(TimeInterval(-daysAgo * 86_400)), hasTime: true, isPending: pending)
    }

    func testAChosenCategoryIsKeptWhenTheBankSendsTheTransactionAgain() throws {
        let repository = makeRepository()
        let original = tx("1", "Amazon", 2_000, .shopping)
        try repository.apply([original], refreshedAccountIDs: [])
        try repository.setUserCategory(.groceries, forTransactionIDs: ["1"])

        XCTAssertEqual(repository.transaction(id: "1")?.category, .groceries)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["1"], "The change is uploaded")

        // The bank refreshes it with its own category (and a corrected description).
        var refreshed = original
        refreshed.rawDescription = "AMAZON MARKETPLACE"
        try repository.apply([refreshed], refreshedAccountIDs: ["a"])
        let stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.category, .groceries)
        XCTAssertEqual(stored.userCategory, .groceries)
        XCTAssertEqual(stored.rawDescription, "AMAZON MARKETPLACE", "Everything else still updates")
    }

    func testGoingBackToTheAutomaticCategory() throws {
        let repository = makeRepository()
        try repository.apply([tx("1", "Nando's", 1_845, .eatingOut)], refreshedAccountIDs: [])
        try repository.setUserCategory(.coffee, forTransactionIDs: ["1"])
        try repository.setUserCategory(nil, forTransactionIDs: ["1"])

        let stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertNil(stored.userCategory)
        XCTAssertEqual(stored.category, .eatingOut, "Worked out again from the merchant")
    }

    func testThePendingPaymentsCategoryCarriesOverWhenItSettles() throws {
        let repository = makeRepository()
        try repository.apply([tx("a:pending:1", "Boots", 899, .shopping, pending: true)], refreshedAccountIDs: ["a"])
        try repository.setUserCategory(.health, forTransactionIDs: ["a:pending:1"])

        try repository.apply([tx("a:1", "Boots", 899, .shopping)], refreshedAccountIDs: ["a"])
        XCTAssertNil(repository.transaction(id: "a:pending:1"))
        XCTAssertEqual(repository.transaction(id: "a:1")?.category, .health)
    }

    func testChangingEveryTransactionFromAMerchant() throws {
        let repository = makeRepository()
        try repository.apply([tx("1", "Deliveroo", 1_500, .eatingOut), tx("2", "Deliveroo", 2_200, .eatingOut, daysAgo: 3),
                              tx("3", "Nando's", 1_800, .eatingOut)], refreshedAccountIDs: [])
        var changes = 0
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {
            changes += 1
        }
        XCTAssertEqual(model.sameMerchantCount, 1)

        model.setCategory(.groceries, includingSameMerchant: true)
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(model.transaction.category, .groceries)
        XCTAssertTrue(model.isCategoryChosenByUser)
        XCTAssertEqual(model.sameMerchantCount, 1, "Still offered, to change them all again")
        XCTAssertEqual(repository.transaction(id: "2")?.category, .groceries)
        XCTAssertEqual(repository.transaction(id: "3")?.category, .eatingOut, "Other merchants are untouched")
    }

    func testHistorySearchAndCategoryFilter() throws {
        let repository = makeRepository()
        try repository.apply([
            tx("1", "Café Nero", 320, .coffee),
            tx("2", "Tesco", 1_250, .groceries, daysAgo: 1),
            tx("3", "Costa Coffee", 340, .coffee, daysAgo: 2),
            tx("4", "TfL Travel", 280, .transport, daysAgo: 2),
        ], refreshedAccountIDs: [])

        let model = HistoryViewModel(repository: repository)
        model.reload()
        XCTAssertEqual(model.days.count, 3, "Grouped by day")
        XCTAssertEqual(model.days.first?.transactions.map(\.id), ["1"], "Newest first")
        XCTAssertFalse(model.isFiltering)

        model.search = "cafe"
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["1"], "Accents and case don't matter")
        model.search = "coffee"
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["1", "3"], "Matches the category name too")
        model.search = ""
        model.category = .transport
        XCTAssertEqual(model.days.flatMap(\.transactions).map(\.id), ["4"])
        XCTAssertTrue(model.isFiltering)
        XCTAssertEqual(model.days.first?.spentMinor, 280)
    }

    func testTheChosenCategorySyncsEncryptedAndOlderRowsReadAsAutomatic() throws {
        let userID = UUID()
        var transaction = tx("1", "Amazon", 2_000, .shopping)
        transaction.userCategory = .groceries
        transaction.category = .groceries

        let row = TransactionSyncRow(stored: transaction, userID: userID)
        XCTAssertEqual(row.content?.userCategory, "groceries")
        XCTAssertEqual(row.bankTransaction?.userCategory, .groceries)
        XCTAssertEqual(row.bankTransaction?.category, .groceries)

        // A row from an earlier version has no userCategory.
        var older = TransactionSyncRow(stored: tx("2", "Amazon", 2_000, .shopping), userID: userID)
        older.content?.userCategory = nil
        XCTAssertNil(older.bankTransaction?.userCategory)
        XCTAssertEqual(older.bankTransaction?.category, .shopping)
    }
}

@MainActor
final class NotesAndExclusionTests: XCTestCase {
    private func tx(_ id: String, _ merchant: String, _ pence: Int, pending: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: .eatingOut, timestamp: Date(), hasTime: true,
                        isPending: pending)
    }

    func testANoteAndExclusionAreSavedKeptOnRefreshAndUploaded() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let dinner = tx("1", "Dishoom", 8_400)
        try repository.apply([dinner, tx("2", "Pret", 600)], refreshedAccountIDs: [])
        repository.markCloudSynced(ids: ["1", "2"], at: Date())

        try repository.setNote("  Team dinner, claimed back  ", excludedFromSpending: true, forTransactionID: "1")
        var stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.note, "Team dinner, claimed back", "Trimmed")
        XCTAssertTrue(stored.isExcludedFromSpending)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["1"])
        XCTAssertEqual(SpendingCalculator.netSpendMinor(repository.transactions(on: Date())), 600, "Left out of today's total")

        try repository.apply([dinner], refreshedAccountIDs: ["a"])
        stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertEqual(stored.note, "Team dinner, claimed back", "The bank doesn't know about notes")
        XCTAssertTrue(stored.isExcludedFromSpending)

        try repository.setNote("   ", excludedFromSpending: false, forTransactionID: "1")
        stored = try XCTUnwrap(repository.transaction(id: "1"))
        XCTAssertNil(stored.note, "A blank note is removed")
        XCTAssertFalse(stored.isExcludedFromSpending)
        XCTAssertTrue(TransactionRepository.matches(stored, "dishoom"))
    }

    func testThePendingPaymentsNoteCarriesOverWhenItSettles() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("a:pending:1", "Uber", 1_450, pending: true)], refreshedAccountIDs: ["a"])
        try repository.setNote("Work trip", excludedFromSpending: true, forTransactionID: "a:pending:1")
        try repository.apply([tx("a:1", "Uber", 1_450)], refreshedAccountIDs: ["a"])
        let settled = try XCTUnwrap(repository.transaction(id: "a:1"))
        XCTAssertEqual(settled.note, "Work trip")
        XCTAssertTrue(settled.isExcludedFromSpending)
    }

    func testSearchFindsNotes() throws {
        var transaction = tx("1", "Amazon", 2_000)
        transaction.note = "Birthday present for Mum"
        XCTAssertTrue(TransactionRepository.matches(transaction, "birthday"))
    }

    func testTheDetailScreenSavesOnlyRealChanges() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([tx("1", "Dishoom", 8_400)], refreshedAccountIDs: [])
        var changes = 0
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {
            changes += 1
        }
        model.saveNote("")
        XCTAssertEqual(changes, 0, "Leaving an empty note empty isn't a change")
        model.saveNote("Anniversary")
        model.setCountsAsSpending(false)
        XCTAssertEqual(changes, 2)
        XCTAssertFalse(model.countsAsSpending)
        XCTAssertEqual(model.transaction.note, "Anniversary")
    }

    func testNotesAndExclusionSyncEncryptedAndOlderRowsReadAsNone() throws {
        var transaction = tx("1", "Dishoom", 8_400)
        transaction.note = "Team dinner"
        transaction.isExcludedFromSpending = true
        let row = TransactionSyncRow(stored: transaction, userID: UUID())
        XCTAssertEqual(row.content?.note, "Team dinner")
        XCTAssertEqual(row.content?.excludedFromSpending, true)
        XCTAssertEqual(row.bankTransaction, transaction)

        var older = TransactionSyncRow(stored: tx("2", "Pret", 600), userID: UUID())
        XCTAssertNil(older.content?.excludedFromSpending, "Not written when false, so the payload is unchanged")
        older.content?.note = nil
        XCTAssertEqual(older.bankTransaction?.isExcludedFromSpending, false)
    }
}

final class ExportTests: XCTestCase {
    func testTheExportedFileIsUTF8WithAByteOrderMarkAndADatedName() {
        let document = CSVDocument(text: "Merchant\r\nCafé\r\n")
        XCTAssertEqual(Array(document.data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: document.data.dropFirst(3), encoding: .utf8), "Merchant\r\nCafé\r\n")
        XCTAssertTrue(CSVDocument.filename("visits", on: Date(timeIntervalSince1970: 1_720_000_000)).hasPrefix("DayLedger visits 2024-07-0"))
    }
}
