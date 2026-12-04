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

final class ExportTests: XCTestCase {
    func testTheExportedFileIsUTF8WithAByteOrderMarkAndADatedName() {
        let document = CSVDocument(text: "Merchant\r\nCafé\r\n")
        XCTAssertEqual(Array(document.data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: document.data.dropFirst(3), encoding: .utf8), "Merchant\r\nCafé\r\n")
        XCTAssertTrue(CSVDocument.filename("visits", on: Date(timeIntervalSince1970: 1_720_000_000)).hasPrefix("DayLedger visits 2024-07-0"))
    }
}
