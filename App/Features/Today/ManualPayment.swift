import Foundation
import SharedModels

/// Payments the user adds themselves (cash, a card the bank link doesn't cover). They are stored
/// and synced like bank transactions, under an account of their own that no bank refresh ever
/// touches, and count in spending like any other payment.
enum ManualPayment {
    /// The account every manual payment belongs to. No bank connection has this id.
    static let accountID = "manual"
    /// Stands where the bank's own category would be.
    static let bankCategory = "MANUAL"
    /// A refund added by hand is marked the way banks mark a card refund, so it is taken off
    /// spending like theirs (`SpendingCalculator.isRefund`).
    static let refundBankCategory = "PURCHASE"

    static func isManual(_ transaction: BankTransaction) -> Bool {
        transaction.accountID == accountID
    }

    /// A new id in the same `"<accountID>:<id>"` shape as bank transactions.
    static func makeID() -> String {
        "\(accountID):\(UUID().uuidString)"
    }
}

extension BankTransaction {
    /// Added by the user rather than fetched from a bank.
    var isManual: Bool { ManualPayment.isManual(self) }
}

/// What the add / edit payment form holds, and the payment it makes.
struct ManualPaymentDraft: Equatable {
    /// Money out (a purchase), or money in: income, or a refund that's taken off spending.
    enum Kind: String, CaseIterable, Hashable {
        case moneyOut
        case income
        case refund

        var isMoneyIn: Bool { self != .moneyOut }
    }

    var kind: Kind = .moneyOut
    /// The amount as typed ("12.50", "£3", "4,99").
    var amountText = ""
    var merchant = ""
    /// The purchase's (or refund's) category. Income is always Income.
    var category: SpendCategory = .other
    var date: Date
    var note = ""
    /// Bought with cash already counted when it was taken out: kept in history but not counted
    /// again ("Count in spending" off). Only for money out.
    var paidWithWithdrawnCash = false

    /// The categories offered: everything a payment out can be (not Income or Transfer).
    static var categories: [SpendCategory] {
        SpendCategory.allCases.filter { $0 != .income && $0 != .transfer }
    }

    /// The longest merchant name kept.
    static let merchantLimit = 60

    init(date: Date = Date(), category: SpendCategory = .other) {
        self.date = date
        self.category = category
    }

    /// The form filled in from a payment the user added earlier.
    init(editing transaction: BankTransaction) {
        if transaction.direction == .credit {
            kind = transaction.category == .income ? .income : .refund
        }
        amountText = GoalAmount.typedText(forMinorUnits: transaction.amountMinor)
        merchant = transaction.merchant
        category = transaction.category == .income ? .other : transaction.category
        date = transaction.timestamp
        note = transaction.note ?? ""
        paidWithWithdrawnCash = transaction.direction == .debit && transaction.isExcludedFromSpending
    }

    /// Changes the category; picking Cash turns on "Paid with cash I already took out".
    mutating func choose(_ category: SpendCategory) {
        self.category = category
        if category == .cash, kind == .moneyOut { paidWithWithdrawnCash = true }
    }

    /// The category the payment is saved with.
    var savedCategory: SpendCategory { kind == .income ? .income : category }

    /// Nil when the amount isn't a positive amount of pounds (and at most the app's largest).
    var amountMinor: Int? { GoalAmount.minorUnits(fromTyped: amountText) }

    var trimmedMerchant: String {
        String(merchant.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.merchantLimit))
    }

    /// Something was typed in the amount field that isn't an amount.
    var isAmountInvalid: Bool {
        !amountText.trimmingCharacters(in: .whitespaces).isEmpty && amountMinor == nil
    }

    var canSave: Bool { amountMinor != nil && !trimmedMerchant.isEmpty }

    /// The payment to save, keeping `existing`'s id when editing. Nil until the form can be saved.
    func transaction(replacing existing: BankTransaction? = nil, newID: () -> String = ManualPayment.makeID) -> BankTransaction? {
        guard let amountMinor, canSave else { return nil }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let excluded = kind == .moneyOut ? paidWithWithdrawnCash : (existing?.isExcludedFromSpending ?? false)
        return BankTransaction(
            id: existing?.id ?? newID(),
            accountID: ManualPayment.accountID,
            merchant: trimmedMerchant,
            // Shown as "On your statement" and searched: the name the user typed.
            rawDescription: trimmedMerchant,
            amountMinor: amountMinor,
            currency: existing?.currency ?? "GBP",
            direction: kind.isMoneyIn ? .credit : .debit,
            bankCategory: kind == .refund ? ManualPayment.refundBankCategory : ManualPayment.bankCategory,
            category: savedCategory,
            timestamp: date,
            hasTime: true,
            isPending: false,
            // Chosen by the user, so it is never sorted again automatically.
            userCategory: savedCategory,
            // An edit keeps the note: the payment's page edits it, and saves it as it closes.
            note: existing.map(\.note) ?? (trimmedNote.isEmpty ? nil : trimmedNote),
            isExcludedFromSpending: excluded
        )
    }
}
