import Foundation
@testable import SharedModels
import XCTest

final class AccountScopeTests: XCTestCase {
    private func payment(_ id: String, account: String, pence: Int = 1_000, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: account, merchant: "Shop", rawDescription: "SHOP", amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: .shopping,
                        timestamp: Date(timeIntervalSince1970: 1_797_422_400), hasTime: true, isPending: false,
                        isExcludedFromSpending: excluded)
    }

    func testALeftOutAccountsPaymentsDontCountButStayListed() {
        var scope = AccountScope()
        XCTAssertTrue(scope.counts(accountID: "joint"))
        scope.setCounts(false, accountID: "joint")
        XCTAssertFalse(scope.counts(accountID: "joint"))

        let payments = [payment("1", account: "current"), payment("2", account: "joint")].map(scope.applied(to:))
        XCTAssertEqual(payments.count, 2)
        XCTAssertFalse(payments[0].isExcludedFromSpending)
        XCTAssertTrue(payments[1].isExcludedFromSpending)
        XCTAssertEqual(SpendingCalculator.netSpendMinor(payments), 1_000)

        scope.setCounts(true, accountID: "joint")
        XCTAssertTrue(scope.excludedAccountIDs.isEmpty)
    }

    func testSpendingByAccountListsCountedAccountsLargestFirstThenLeftOutOnes() {
        let scope = AccountScope(excludedAccountIDs: ["joint"])
        let payments = [
            payment("1", account: "current", pence: 500),
            payment("2", account: "card", pence: 2_000),
            payment("3", account: "joint", pence: 9_000),
            payment("4", account: "savings", pence: 700, excluded: true),
        ].map(scope.applied(to:))
        let rows = scope.spendingByAccount(payments)
        XCTAssertEqual(rows.map(\.accountID), ["card", "current", "joint"])
        XCTAssertEqual(rows.map(\.spentMinor), [2_000, 500, 0])
        XCTAssertEqual(rows.map(\.isLeftOut), [false, false, true])
    }

    func testStorage() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AccountScopeTests.\(UUID().uuidString)"))
        XCTAssertEqual(AccountScope.read(from: defaults), AccountScope())
        AccountScope(excludedAccountIDs: ["b", "a"]).write(to: defaults)
        XCTAssertEqual(AccountScope.read(from: defaults).excludedAccountIDs, ["a", "b"])
        AccountScope().write(to: defaults)
        XCTAssertNil(defaults.object(forKey: AccountScope.storageKey))
    }
}
