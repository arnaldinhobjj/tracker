import SharedModels
import XCTest
@testable import DayLedger

/// The user's own categories through the app: stored payments, budgets and rules, and what
/// deleting one does to them.
@MainActor
final class CustomCategoryTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private let pets = CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "CustomCategoryTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        CustomCategories.load(from: defaults)
        CustomCategories.replace(with: [pets])
    }

    override func tearDown() async throws {
        CustomCategories.replace(with: [])
        defaults.removePersistentDomain(forName: suiteName)
        try await super.tearDown()
    }

    private func tx(_ id: String, _ merchant: String) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: 2_000,
                        direction: .debit, bankCategory: "PURCHASE", category: .shopping, timestamp: Date(), hasTime: true,
                        isPending: false)
    }

    func testPaymentsBudgetsAndRulesUseACustomCategoryAndDeletingItMovesThemToOther() throws {
        let settings = AppSettings(defaults: defaults)
        let rules = MerchantCategoryRules(settings: settings)
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.rules = rules
        try repository.apply([tx("1", "Pets at Home"), tx("2", "Tesco")], refreshedAccountIDs: [])

        try repository.setUserCategory(pets.category, forTransactionIDs: ["1"])
        rules.set(pets.category, for: "Pets at Home")
        settings.categoryBudgets = [pets.category: 4_000, .groceries: 30_000]

        XCTAssertEqual(repository.transaction(id: "1")?.category, pets.category)
        XCTAssertEqual(repository.transaction(id: "1")?.category.displayName, "Pets")
        try repository.apply([tx("3", "PETS AT HOME")], refreshedAccountIDs: [])
        XCTAssertEqual(repository.transaction(id: "3")?.category, pets.category, "The rule applies to new payments")
        // Kept on the iPhone: a fresh start reads the same.
        CustomCategories.load(from: defaults)
        let reopened = AppSettings(defaults: defaults)
        XCTAssertEqual(reopened.categoryBudgets[pets.category], 4_000)
        XCTAssertEqual(reopened.merchantCategoryRules.first?.category, pets.category)

        // Delete it, as the editor does.
        XCTAssertEqual(rules.count(for: pets.category), 1)
        rules.repository = repository
        rules.deleteCustomCategory(pets)

        XCTAssertEqual(CustomCategories.all, [])
        XCTAssertEqual(repository.transaction(id: "1")?.category, .other)
        XCTAssertEqual(repository.transaction(id: "1")?.userCategory, .other, "Still the user's choice, so a bank refresh keeps it")
        // Stored as Other, so filtering History to Other finds them.
        XCTAssertEqual(Set(repository.history(category: .other).map(\.id)), ["1", "3"])
        XCTAssertTrue(repository.history(category: pets.category).isEmpty)
        XCTAssertEqual(repository.transaction(id: "2")?.category, .shopping)
        XCTAssertEqual(rules.all, [])
        let afterDelete = AppSettings(defaults: defaults)
        XCTAssertEqual(afterDelete.categoryBudgets, [.groceries: 30_000], "Its budget is gone, not moved to Other")
    }
}
