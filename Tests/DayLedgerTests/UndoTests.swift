import AccountKit
import SharedModels
import XCTest
@testable import DayLedger

/// The Undo bar: after a category change, a split or deleting a payment added by hand, Undo puts
/// everything back exactly, the merchant's rule included.
@MainActor
final class UndoTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_765_000_000)

    override func setUp() {
        super.setUp()
        // Another test's AppEnvironment in UI-test mode turns the shared bar off.
        UndoCenter.shared.isEnabled = true
    }

    override func tearDown() {
        UndoCenter.shared.dismiss()
        super.tearDown()
    }

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func tx(_ id: String, _ merchant: String, _ category: SpendCategory, user: SpendCategory? = nil) -> BankTransaction {
        var transaction = BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant.uppercased(),
                                          amountMinor: 3_000, direction: .debit, bankCategory: "PURCHASE", category: category,
                                          timestamp: day, hasTime: true, isPending: false)
        transaction.userCategory = user
        return transaction
    }

    func testUndoingACategoryChangeForAMerchantPutsBackCategoriesAndTheRule() throws {
        let defaults = UserDefaults(suiteName: "undo.\(UUID().uuidString)")!
        let repository = makeRepository()
        repository.rules = MerchantCategoryRules(settings: AppSettings(defaults: defaults))
        repository.rules?.set(.shopping, for: "Tesco")
        try repository.apply([tx("1", "Tesco", .groceries), tx("2", "Tesco", .shopping, user: .shopping)], refreshedAccountIDs: [])
        let before = ["1", "2"].map { repository.transaction(id: $0) }
        var changes = 0
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {
            changes += 1
        }

        model.setCategory(.home, includingSameMerchant: true)
        XCTAssertEqual(repository.transaction(id: "2")?.category, .home)
        XCTAssertEqual(repository.rules?.category(for: "Tesco"), .home)
        XCTAssertNotNil(UndoCenter.shared.current, "The Undo bar is offered")

        UndoCenter.shared.performUndo()
        for (id, old) in zip(["1", "2"], before) {
            XCTAssertEqual(repository.transaction(id: id)?.category, old?.category, "Payment \(id)'s category is back")
            XCTAssertEqual(repository.transaction(id: id)?.userCategory, old?.userCategory, "And whether the user chose it")
        }
        XCTAssertEqual(repository.rules?.category(for: "Tesco"), .shopping, "The earlier rule is back")
        XCTAssertEqual(model.transaction.category, before[0]?.category, "The page shows it too")
        XCTAssertEqual(changes, 2, "The change and the undo both refresh other screens")
        XCTAssertNil(UndoCenter.shared.current, "Undo works once")
    }

    func testUndoingAChangeToJustThisPaymentLeavesTheRuleAlone() throws {
        let defaults = UserDefaults(suiteName: "undo.\(UUID().uuidString)")!
        let repository = makeRepository()
        repository.rules = MerchantCategoryRules(settings: AppSettings(defaults: defaults))
        try repository.apply([tx("1", "Tesco", .groceries)], refreshedAccountIDs: [])
        let model = TransactionDetailModel(transaction: try XCTUnwrap(repository.transaction(id: "1")), repository: repository) {}

        model.setCategory(.home, includingSameMerchant: false)
        repository.rules?.set(.health, for: "Tesco") // Set elsewhere in the meantime.
        UndoCenter.shared.performUndo()

        XCTAssertEqual(repository.transaction(id: "1")?.category, .groceries)
        XCTAssertNil(repository.transaction(id: "1")?.userCategory, "Back to automatic, not chosen")
        XCTAssertEqual(repository.rules?.category(for: "Tesco"), .health, "A rule this change didn't touch is kept")
    }

    func testADeletedManualPaymentComesBackWithItsSplit() throws {
        let repository = makeRepository()
        var payment = tx("manual:1", "Corner shop", .groceries)
        payment.accountID = ManualPayment.accountID
        payment.note = "Milk"
        try repository.saveManualPayment(payment)
        let split = TransactionSplit(parts: [.init(amountMinor: 2_000, category: .groceries), .init(amountMinor: 1_000, category: .home)])
        XCTAssertTrue(try repository.setSplit(split, forTransactionID: "manual:1"))
        let saved = try XCTUnwrap(repository.transaction(id: "manual:1"))

        XCTAssertTrue(try repository.deleteManualPayment(id: "manual:1"))
        AddTransactionView.restore(saved, split: split, in: repository)

        let restored = try XCTUnwrap(repository.transaction(id: "manual:1"))
        XCTAssertEqual(restored.amountMinor, saved.amountMinor)
        XCTAssertEqual(restored.merchant, "Corner shop")
        XCTAssertEqual(restored.note, "Milk")
        XCTAssertTrue(restored.isManual)
        XCTAssertEqual(repository.split(forTransactionID: "manual:1"), split)
    }

    func testANewerChangeReplacesTheOffer() {
        var undone: [Int] = []
        UndoCenter.shared.offer("First") { undone.append(1) }
        UndoCenter.shared.offer("Second") { undone.append(2) }
        XCTAssertEqual(UndoCenter.shared.current?.message, "Second")
        UndoCenter.shared.performUndo()
        UndoCenter.shared.performUndo()
        XCTAssertEqual(undone, [2], "Only the latest, and only once")
    }

    func testTheOfferGoesAwayByItself() async throws {
        let center = UndoCenter()
        center.duration = .milliseconds(50)
        center.offer("Gone soon") {}
        XCTAssertNotNil(center.current)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(center.current)
    }
}
