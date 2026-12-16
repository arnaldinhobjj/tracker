import AccountKit
import Foundation
import SharedModels
import SwiftData

/// SwiftData cache of bank transactions, so the app works offline. Changing stored properties
/// needs a new schema version (see SchemaVersions.swift).
@Model
final class StoredTransaction {
    @Attribute(.unique) var id: String
    var accountID: String
    var merchant: String
    var rawDescription: String
    var amountMinor: Int
    var currency: String
    var directionRaw: String
    var bankCategory: String
    var categoryRaw: String
    var timestamp: Date
    var hasTime: Bool
    var isPending: Bool
    var updatedAt: Date
    /// When this row was last known to match the cloud copy (pushed or pulled). Nil: never synced.
    /// Optional so existing stores migrate without a default.
    var cloudSyncedAt: Date?
    /// True while this row has local changes the cloud doesn't have yet. Kept alongside the dates
    /// so the rows to upload can be fetched with a predicate (SchemaV2).
    var needsCloudPush: Bool = true
    /// The category the user chose (then `categoryRaw` is the same), kept when the bank sends the
    /// transaction again. Nil: automatic (SchemaV3).
    var userCategoryRaw: String?
    /// The user's note (SchemaV4).
    var note: String?
    /// The user left this out of spending (SchemaV4).
    var isExcludedFromSpending: Bool = false
    /// Added by the user (`ManualPayment`), not fetched from a bank: bank refreshes never replace
    /// or remove it. Follows the account id, so a copy pulled from the cloud gets it too (SchemaV6).
    var isManual: Bool = false
    /// The parts the user split this payment into (encoded `TransactionSplit`), or a note that a
    /// bank update removed them. Nil: not split. Bank refreshes keep it while the amount stays the
    /// same (SchemaV7).
    var splitData: Data?

    init(_ transaction: BankTransaction, updatedAt: Date = Date()) {
        id = transaction.id
        accountID = transaction.accountID
        merchant = transaction.merchant
        rawDescription = transaction.rawDescription
        amountMinor = transaction.amountMinor
        currency = transaction.currency
        directionRaw = transaction.direction.rawValue
        bankCategory = transaction.bankCategory
        categoryRaw = transaction.category.rawValue
        userCategoryRaw = transaction.userCategory?.rawValue
        note = transaction.note
        isExcludedFromSpending = transaction.isExcludedFromSpending
        isManual = ManualPayment.isManual(transaction)
        timestamp = transaction.timestamp
        hasTime = transaction.hasTime
        isPending = transaction.isPending
        self.updatedAt = updatedAt
    }

    func update(from transaction: BankTransaction, at date: Date = Date()) {
        merchant = transaction.merchant
        rawDescription = transaction.rawDescription
        amountMinor = transaction.amountMinor
        currency = transaction.currency
        directionRaw = transaction.direction.rawValue
        bankCategory = transaction.bankCategory
        categoryRaw = transaction.category.rawValue
        userCategoryRaw = transaction.userCategory?.rawValue
        note = transaction.note
        isExcludedFromSpending = transaction.isExcludedFromSpending
        timestamp = transaction.timestamp
        hasTime = transaction.hasTime
        isPending = transaction.isPending
        updatedAt = date
        needsCloudPush = true
    }

    var domain: BankTransaction {
        BankTransaction(
            id: id,
            accountID: accountID,
            merchant: merchant,
            rawDescription: rawDescription,
            amountMinor: amountMinor,
            currency: currency,
            direction: TransactionDirection(rawValue: directionRaw) ?? .debit,
            bankCategory: bankCategory,
            category: SpendCategory(rawValue: categoryRaw) ?? .other,
            timestamp: timestamp,
            hasTime: hasTime,
            isPending: isPending,
            userCategory: userCategoryRaw.flatMap(SpendCategory.init(rawValue:)),
            note: note,
            isExcludedFromSpending: isExcludedFromSpending
        )
    }

    // MARK: Split payments

    /// How the user split this payment; nil when they haven't.
    var split: TransactionSplit? {
        get { TransactionSplit.decoded(from: splitData) }
        set { splitData = newValue?.encoded() }
    }

    /// What spending sees: the parts of a split payment, otherwise the payment itself.
    var payments: [BankTransaction] {
        let transaction = domain
        guard splitData != nil else { return [transaction] }
        return TransactionSplit.payments(for: transaction, split: split)
    }
}

// MARK: - Sync

extension TransactionSplit {
    init(syncContent content: TransactionSplitSyncContent) {
        self.init(parts: content.parts.map {
            Part(amountMinor: $0.amountMinor, categoryRaw: $0.category, excludedFromSpending: $0.excludedFromSpending == true)
        })
        removedFromAmountMinor = content.removedFromAmountMinor
    }

    var syncContent: TransactionSplitSyncContent {
        TransactionSplitSyncContent(parts: parts.map {
            .init(amountMinor: $0.amountMinor, category: $0.categoryRaw, excludedFromSpending: $0.excludedFromSpending)
        },
                                    removedFromAmountMinor: removedFromAmountMinor)
    }
}

extension TransactionSyncRow {
    /// A copy that carries `stored`'s split inside its (to be sealed) content.
    func withSplit(of stored: StoredTransaction) -> TransactionSyncRow {
        var copy = self
        copy.content?.split = stored.split?.syncContent
        return copy
    }

    /// The split the row carries; nil when it has none (or was written by an earlier version).
    var split: TransactionSplit? {
        content?.split.map(TransactionSplit.init(syncContent:))
    }
}
