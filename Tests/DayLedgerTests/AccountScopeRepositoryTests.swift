import SharedModels
import XCTest
@testable import DayLedger

/// A left-out account's payments come out of every list read with "Count in spending" off, while
/// the payment's own page reads it as stored.
@MainActor
final class AccountScopeRepositoryTests: XCTestCase {
    func testListReadsLeaveTheAccountOutOfSpending() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let now = Date()
        func tx(_ id: String, _ account: String) -> BankTransaction {
            BankTransaction(id: id, accountID: account, merchant: "Shop", rawDescription: "SHOP", amountMinor: 1_000,
                            direction: .debit, bankCategory: "PURCHASE", category: .shopping, timestamp: now,
                            hasTime: true, isPending: false)
        }
        try repository.apply([tx("1", "current"), tx("2", "joint")], refreshedAccountIDs: [])
        repository.accountScope = { AccountScope(excludedAccountIDs: ["joint"]) }

        let today = repository.transactions(from: now.addingTimeInterval(-60), to: now.addingTimeInterval(60))
        XCTAssertEqual(today.count, 2, "Still listed")
        XCTAssertEqual(SpendingCalculator.netSpendMinor(today), 1_000, "Only the counted account")
        XCTAssertEqual(repository.history().first { $0.id == "2" }?.isExcludedFromSpending, true)
        XCTAssertEqual(repository.allPayments().filter(\.isExcludedFromSpending).map(\.id), ["2"])
        XCTAssertEqual(repository.transaction(id: "2")?.isExcludedFromSpending, false, "The page shows the payment's own switch")
    }
}
