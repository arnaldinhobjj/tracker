import AccountKit
import SharedModels
import XCTest
@testable import DayLedger

/// Payments the user adds by hand: what the form accepts, and how they are stored, refreshed,
/// synced and deleted.
@MainActor
final class ManualPaymentTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_765_000_000)

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    private func draft(amount: String = "4.50", merchant: String = "Corner shop", note: String = "") -> ManualPaymentDraft {
        var draft = ManualPaymentDraft(date: day, category: .groceries)
        draft.amountText = amount
        draft.merchant = merchant
        draft.note = note
        return draft
    }

    private func bank(_ id: String, pending: Bool = false, amount: Int = 1_000) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc", merchant: "Tesco", rawDescription: "TESCO", amountMinor: amount, direction: .debit,
                        bankCategory: "PURCHASE", category: .groceries, timestamp: day, hasTime: true, isPending: pending)
    }

    // MARK: The form

    func testTheFormNeedsAnAmountAndAMerchant() {
        XCTAssertTrue(draft().canSave)
        XCTAssertFalse(draft(amount: "").canSave)
        XCTAssertFalse(draft(amount: "0").canSave, "Nothing paid isn't a payment")
        XCTAssertFalse(draft(amount: "-3").canSave)
        XCTAssertFalse(draft(merchant: "   ").canSave)
        XCTAssertTrue(draft(amount: "abc").isAmountInvalid)
        XCTAssertFalse(draft(amount: "").isAmountInvalid, "An empty field isn't an error yet")
    }

    func testAmountsAreReadAsPounds() {
        XCTAssertEqual(draft(amount: "4.50").amountMinor, 450)
        XCTAssertEqual(draft(amount: "£12").amountMinor, 1_200)
        XCTAssertEqual(draft(amount: "4,99").amountMinor, 499, "The decimal pad's comma")
        XCTAssertEqual(draft(amount: "1,250.00").amountMinor, 125_000)
        XCTAssertNil(draft(amount: "4.555").amountMinor)
    }

    func testTheDraftMakesAManualPaymentChosenByTheUser() throws {
        let payment = try XCTUnwrap(draft(merchant: "  Market stall ", note: "  apples ").transaction(newID: { "manual:x" }))

        XCTAssertEqual(payment.id, "manual:x")
        XCTAssertTrue(payment.isManual)
        XCTAssertEqual(payment.merchant, "Market stall")
        XCTAssertEqual(payment.amountMinor, 450)
        XCTAssertEqual(payment.direction, .debit)
        XCTAssertEqual(payment.category, .groceries)
        XCTAssertEqual(payment.userCategory, .groceries, "Never sorted again automatically")
        XCTAssertEqual(payment.timestamp, day)
        XCTAssertFalse(payment.isPending)
        XCTAssertEqual(payment.note, "apples")
        XCTAssertNil(draft(note: "   ").transaction()?.note, "A blank note is no note")
        XCTAssertTrue(SpendingCalculator.isSpend(payment), "It counts in spending")
    }

    func testEditingKeepsTheIdExclusionAndNote() throws {
        var original = try XCTUnwrap(draft(note: "apples").transaction(newID: { "manual:1" }))
        original.isExcludedFromSpending = true
        var edit = ManualPaymentDraft(editing: original)
        XCTAssertEqual(edit.amountText, "4.50")
        XCTAssertEqual(edit.merchant, "Corner shop")
        edit.amountText = "6"
        edit.note = "ignored"

        let saved = try XCTUnwrap(edit.transaction(replacing: original, newID: { "manual:other" }))

        XCTAssertEqual(saved.id, "manual:1")
        XCTAssertEqual(saved.amountMinor, 600)
        XCTAssertTrue(saved.isExcludedFromSpending)
        XCTAssertEqual(saved.note, "apples", "The page edits the note, so the form never overwrites it")
    }

    func testIncomeAndTransfersAreNotOffered() {
        XCTAssertFalse(ManualPaymentDraft.categories.contains(.income))
        XCTAssertFalse(ManualPaymentDraft.categories.contains(.transfer))
        XCTAssertTrue(ManualPaymentDraft.categories.contains(.cash))
        XCTAssertTrue(ManualPaymentDraft.categories.contains(.other))
    }

    func testANewIdIsUniqueAndInTheManualAccount() {
        let first = ManualPayment.makeID()
        XCTAssertTrue(first.hasPrefix("manual:"))
        XCTAssertNotEqual(first, ManualPayment.makeID())
    }

    // MARK: The store

    func testAManualPaymentIsSavedEditedAndCountedForTheDay() throws {
        let repository = makeRepository()
        let payment = try XCTUnwrap(draft().transaction(newID: { "manual:1" }))

        try repository.saveManualPayment(payment, now: day)
        XCTAssertEqual(repository.transactions(on: day).map(\.id), ["manual:1"])
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["manual:1"], "Synced like any transaction")
        XCTAssertTrue(try XCTUnwrap(repository.allStored().first).isManual)

        repository.markCloudSynced(ids: ["manual:1"], at: day.addingTimeInterval(1))
        var edit = ManualPaymentDraft(editing: payment)
        edit.amountText = "7.25"
        try repository.saveManualPayment(try XCTUnwrap(edit.transaction(replacing: payment)), now: day.addingTimeInterval(2))

        XCTAssertEqual(repository.transaction(id: "manual:1")?.amountMinor, 725)
        XCTAssertEqual(repository.allStored().count, 1)
        XCTAssertEqual(repository.cloudDirty().map(\.id), ["manual:1"], "The change is uploaded")
    }

    func testABankTransactionIsNeverSavedOrDeletedAsAManualOne() throws {
        let repository = makeRepository()
        try repository.apply([bank("acc:1")], refreshedAccountIDs: [])

        var changed = bank("acc:1", amount: 1)
        changed.merchant = "Changed"
        try repository.saveManualPayment(changed)
        XCTAssertFalse(try repository.deleteManualPayment(id: "acc:1"))

        XCTAssertEqual(repository.transaction(id: "acc:1")?.amountMinor, 1_000)
        XCTAssertEqual(repository.transaction(id: "acc:1")?.merchant, "Tesco")
    }

    func testABankRefreshNeverRemovesOrChangesAManualPayment() throws {
        let repository = makeRepository()
        let payment = try XCTUnwrap(draft().transaction(newID: { "manual:1" }))
        try repository.saveManualPayment(payment)
        try repository.apply([bank("acc:p", pending: true)], refreshedAccountIDs: ["acc"])

        // Every account refreshed, the pending payment settled, and a (bad) bank row with the same id.
        var clash = bank("manual:1", amount: 99)
        clash.accountID = ManualPayment.accountID
        try repository.apply([bank("acc:s"), clash], refreshedAccountIDs: ["acc", ManualPayment.accountID])

        XCTAssertEqual(Set(repository.allStored().map(\.id)), ["manual:1", "acc:s"], "Only the pending bank payment was replaced")
        XCTAssertEqual(repository.transaction(id: "manual:1")?.amountMinor, 450, "The user's payment is untouched")
        XCTAssertEqual(repository.transaction(id: "manual:1")?.merchant, "Corner shop")
    }

    func testDeletingAManualPaymentRecordsItForTheCloud() throws {
        let repository = makeRepository()
        var deleted: [BankTransaction] = []
        repository.onDeleted = { deleted += $0 }
        let payment = try XCTUnwrap(draft().transaction(newID: { "manual:1" }))
        try repository.saveManualPayment(payment)

        XCTAssertTrue(try repository.deleteManualPayment(id: "manual:1"))

        XCTAssertNil(repository.transaction(id: "manual:1"))
        XCTAssertEqual(deleted.map(\.id), ["manual:1"], "Cloud sync sends the deletion to other devices")
        XCTAssertFalse(try repository.deleteManualPayment(id: "manual:1"), "Already gone")
    }

    func testAManualPaymentPulledFromTheCloudIsStillManual() throws {
        let repository = makeRepository()
        let payment = try XCTUnwrap(draft(note: "apples").transaction(newID: { "manual:1" }))
        let row = TransactionSyncRow(stored: payment, userID: UUID())

        XCTAssertTrue(try repository.applyRemote([row], now: day))

        let stored = try XCTUnwrap(repository.allStored().first)
        XCTAssertTrue(stored.isManual)
        XCTAssertEqual(stored.domain, payment)
    }
}

/// Money in by hand (income and refunds) and purchases paid with cash already taken out.
@MainActor
final class ManualMoneyInTests: XCTestCase {
    private let day = Date(timeIntervalSince1970: 1_765_000_000)

    private func draft(_ kind: ManualPaymentDraft.Kind, category: SpendCategory = .shopping) -> ManualPaymentDraft {
        var draft = ManualPaymentDraft(date: day, category: category)
        draft.kind = kind
        draft.amountText = "20"
        draft.merchant = "Someone"
        return draft
    }

    func testIncomeIsMoneyInCountedAsIncomeNotSpending() throws {
        let income = try XCTUnwrap(draft(.income).transaction(newID: { "manual:i" }))
        XCTAssertEqual(income.direction, .credit)
        XCTAssertEqual(income.category, .income)
        XCTAssertFalse(SpendingCalculator.isSpend(income))
        XCTAssertFalse(SpendingCalculator.isRefund(income), "Income isn't taken off spending")
        XCTAssertEqual(SpendingCalculator.netSpendMinor([income]), 0)
    }

    func testARefundIsTakenOffSpendingInItsCategory() throws {
        let refund = try XCTUnwrap(draft(.refund).transaction(newID: { "manual:r" }))
        XCTAssertEqual(refund.direction, .credit)
        XCTAssertEqual(refund.category, .shopping)
        XCTAssertTrue(refund.isManual)
        XCTAssertTrue(SpendingCalculator.isRefund(refund))
        let purchase = try XCTUnwrap(draft(.moneyOut).transaction(newID: { "manual:p" }))
        XCTAssertEqual(SpendingCalculator.netSpendMinor([purchase, refund]), 0)
    }

    func testPickingCashTurnsOnTheWithdrawnCashSwitchWhichLeavesItOutOfSpending() throws {
        var cash = draft(.moneyOut, category: .other)
        XCTAssertFalse(cash.paidWithWithdrawnCash)
        cash.choose(.cash)
        XCTAssertTrue(cash.paidWithWithdrawnCash, "On by default for Cash")
        let payment = try XCTUnwrap(cash.transaction(newID: { "manual:c" }))
        XCTAssertTrue(payment.isExcludedFromSpending, "The withdrawal already counted")
        XCTAssertFalse(SpendingCalculator.isSpend(payment))

        var chosen = draft(.moneyOut, category: .groceries)
        chosen.paidWithWithdrawnCash = true
        XCTAssertTrue(try XCTUnwrap(chosen.transaction()).isExcludedFromSpending, "Or when the user turns it on")
    }

    func testEditingMoneyInKeepsItsKind() throws {
        let refund = try XCTUnwrap(draft(.refund).transaction(newID: { "manual:r" }))
        XCTAssertEqual(ManualPaymentDraft(editing: refund).kind, .refund)
        let income = try XCTUnwrap(draft(.income).transaction(newID: { "manual:i" }))
        let edit = ManualPaymentDraft(editing: income)
        XCTAssertEqual(edit.kind, .income)
        XCTAssertEqual(try XCTUnwrap(edit.transaction(replacing: income)).category, .income)
    }
}
