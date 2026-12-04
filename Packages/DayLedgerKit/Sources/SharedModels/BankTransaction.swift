import Foundation

/// Whether money left or entered the account.
public enum TransactionDirection: String, Codable, Sendable, Hashable {
    case debit
    case credit
}

/// A bank transaction normalised from whichever aggregator produced it.
///
/// Amounts are stored as positive integers in minor units (pence) to avoid
/// floating point errors; `direction` says which way the money moved.
public struct BankTransaction: Codable, Hashable, Identifiable, Sendable {
    /// Stable identifier: `"<accountID>:<provider transaction id>"`.
    public var id: String
    public var accountID: String
    /// Human-friendly merchant name (cleaned up from the bank description when needed).
    public var merchant: String
    /// The raw description from the bank statement.
    public var rawDescription: String
    /// Always positive, in minor units (pence for GBP).
    public var amountMinor: Int
    /// ISO 4217 currency code, e.g. "GBP".
    public var currency: String
    public var direction: TransactionDirection
    /// The aggregator's own category, e.g. TrueLayer's "PURCHASE" or "TRANSFER".
    public var bankCategory: String
    /// The category shown and counted: the user's choice when they made one, otherwise the
    /// automatic one.
    public var category: SpendCategory
    /// The category the user chose, which bank refreshes don't change. Nil: automatic.
    /// (Optional, so JSON from earlier versions still decodes.)
    public var userCategory: SpendCategory?
    /// The user's own note ("dinner with Sam"). Nil when there's none.
    public var note: String?
    /// The user left this out of spending totals and budgets (a reimbursed expense, a bill
    /// someone else paid back). Only affects spending; the transaction is still listed.
    public var isExcludedFromSpending: Bool
    public var timestamp: Date
    /// `false` when the bank only supplied a date (settled transactions often have no time).
    public var hasTime: Bool
    public var isPending: Bool

    public init(
        id: String,
        accountID: String,
        merchant: String,
        rawDescription: String,
        amountMinor: Int,
        currency: String = "GBP",
        direction: TransactionDirection,
        bankCategory: String,
        category: SpendCategory,
        timestamp: Date,
        hasTime: Bool,
        isPending: Bool,
        userCategory: SpendCategory? = nil,
        note: String? = nil,
        isExcludedFromSpending: Bool = false
    ) {
        self.id = id
        self.accountID = accountID
        self.merchant = merchant
        self.rawDescription = rawDescription
        self.amountMinor = amountMinor
        self.currency = currency
        self.direction = direction
        self.bankCategory = bankCategory
        self.category = userCategory ?? category
        self.userCategory = userCategory
        self.note = note
        self.isExcludedFromSpending = isExcludedFromSpending
        self.timestamp = timestamp
        self.hasTime = hasTime
        self.isPending = isPending
    }

    // Decoding tolerates JSON written before notes and exclusions existed (pending deletions
    // stored by earlier versions).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        accountID = try c.decode(String.self, forKey: .accountID)
        merchant = try c.decode(String.self, forKey: .merchant)
        rawDescription = try c.decode(String.self, forKey: .rawDescription)
        amountMinor = try c.decode(Int.self, forKey: .amountMinor)
        currency = try c.decode(String.self, forKey: .currency)
        direction = try c.decode(TransactionDirection.self, forKey: .direction)
        bankCategory = try c.decode(String.self, forKey: .bankCategory)
        category = try c.decode(SpendCategory.self, forKey: .category)
        userCategory = try c.decodeIfPresent(SpendCategory.self, forKey: .userCategory)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        isExcludedFromSpending = try c.decodeIfPresent(Bool.self, forKey: .isExcludedFromSpending) ?? false
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        hasTime = try c.decode(Bool.self, forKey: .hasTime)
        isPending = try c.decode(Bool.self, forKey: .isPending)
    }

    /// True when the user changed anything the bank doesn't know about.
    public var hasUserEdits: Bool {
        userCategory != nil || note != nil || isExcludedFromSpending
    }

    /// Signed amount in minor units: negative for money out.
    public var signedAmountMinor: Int {
        direction == .debit ? -amountMinor : amountMinor
    }
}
