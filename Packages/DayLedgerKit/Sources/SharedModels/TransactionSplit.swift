import Foundation

/// A payment divided into 2 to 5 parts, each with its own amount and category (a supermarket
/// shop that was half groceries and half home, a meal split with a friend's share under Other).
///
/// The split is stored on the payment itself. Everything that counts spending (totals, budgets,
/// charts, widgets, exports) sees the parts in its place, as separate payments with ids derived
/// from the payment's (`"<id>#1"`, `"<id>#2"`, ...), through `payments(for:)`. A tap on a part
/// opens the payment it came from (`parentID(ofPartID:)`).
public struct TransactionSplit: Codable, Hashable, Sendable {
    /// One part: how much of the payment, and where it counts.
    public struct Part: Codable, Hashable, Sendable {
        public var amountMinor: Int
        /// `SpendCategory` raw value. Kept as text so a category of the user's that was deleted
        /// (or that this device doesn't know yet) reads as Other instead of failing to decode.
        public var categoryRaw: String
        /// True for a part that stays in history but not in spending: other people's share of a
        /// bill the user paid (split from a receipt). Nil (older splits) counts.
        public var excludedFromSpending: Bool?

        public init(amountMinor: Int, category: SpendCategory, excludedFromSpending: Bool = false) {
            self.amountMinor = amountMinor
            categoryRaw = category.rawValue
            self.excludedFromSpending = excludedFromSpending ? true : nil
        }

        public init(amountMinor: Int, categoryRaw: String, excludedFromSpending: Bool = false) {
            self.amountMinor = amountMinor
            self.categoryRaw = categoryRaw
            self.excludedFromSpending = excludedFromSpending ? true : nil
        }

        public var countsInSpending: Bool { excludedFromSpending != true }

        public var category: SpendCategory { SpendCategory(rawValue: categoryRaw) ?? .other }
    }

    public static let minimumParts = 2
    public static let maximumParts = 5
    /// Between a payment's id and a part's number. Bank, manual and imported ids never contain it.
    public static let partSeparator: Character = "#"

    /// The parts, in the order the user entered them. Empty once the split was removed.
    public var parts: [Part]
    /// Set when the bank changed the payment's amount, so the split no longer added up and was
    /// removed: the amount the payment had when it was split. The payment's page says so.
    public var removedFromAmountMinor: Int?

    public init(parts: [Part]) {
        self.parts = parts
        removedFromAmountMinor = nil
    }

    /// What's left after the bank changed a split payment's amount from `amountMinor`.
    public static func removed(fromAmountMinor amountMinor: Int) -> TransactionSplit {
        var split = TransactionSplit(parts: [])
        split.removedFromAmountMinor = amountMinor
        return split
    }

    /// The parts' total.
    public var totalMinor: Int { parts.reduce(0) { $0 + $1.amountMinor } }

    // MARK: Checking

    public enum Problem: Equatable, Sendable {
        case tooFewParts
        case tooManyParts
        /// A part with nothing (or less than nothing) in it.
        case emptyPart
        /// The parts add up to more than the payment: by this much.
        case over(Int)
        /// The parts add up to less than the payment: this much is left to put in a part.
        case under(Int)
    }

    /// What stops these parts from splitting a payment of `totalMinor`; nil when they can.
    public func problem(totalMinor total: Int) -> Problem? {
        if parts.count < Self.minimumParts { return .tooFewParts }
        if parts.count > Self.maximumParts { return .tooManyParts }
        if parts.contains(where: { $0.amountMinor <= 0 }) { return .emptyPart }
        let difference = totalMinor - total
        if difference > 0 { return .over(difference) }
        if difference < 0 { return .under(-difference) }
        return nil
    }

    public func isValid(totalMinor: Int) -> Bool {
        removedFromAmountMinor == nil && problem(totalMinor: totalMinor) == nil
    }

    /// Whether a payment can be split at all: money out (spending or a refund isn't split), more
    /// than a penny per part, and not a transfer between the user's own accounts.
    public static func canSplit(_ transaction: BankTransaction) -> Bool {
        transaction.direction == .debit && transaction.category != .transfer
            && transaction.amountMinor >= minimumParts && !isPartID(transaction.id)
    }

    // MARK: Even parts

    /// `count` parts of `totalMinor` as even as pennies allow, in `category`. The pennies that
    /// don't divide go to the first parts, one each: £10 in three is £3.34, £3.33, £3.33.
    public static func even(totalMinor: Int, count: Int, category: SpendCategory) -> TransactionSplit {
        let count = min(max(count, minimumParts), maximumParts)
        let share = totalMinor / count
        let remainder = totalMinor % count
        return TransactionSplit(parts: (0..<count).map { index in
            Part(amountMinor: share + (index < remainder ? 1 : 0), category: category)
        })
    }

    // MARK: Ids

    /// `"<parentID>#<number>"`, numbered from 1.
    public static func partID(parentID: String, number: Int) -> String {
        "\(parentID)\(partSeparator)\(number)"
    }

    /// The payment a part came from, or nil when `id` isn't a part's.
    public static func parentID(ofPartID id: String) -> String? {
        guard let number = partNumber(ofPartID: id) else { return nil }
        return String(id.dropLast(String(number).count + 1))
    }

    /// A part's number (from 1), or nil when `id` isn't a part's.
    public static func partNumber(ofPartID id: String) -> Int? {
        guard let separator = id.lastIndex(of: partSeparator), separator != id.startIndex else { return nil }
        let digits = id[id.index(after: separator)...]
        guard digits.count == 1, let number = Int(digits), (1...maximumParts).contains(number) else { return nil }
        return number
    }

    public static func isPartID(_ id: String) -> Bool { partNumber(ofPartID: id) != nil }

    // MARK: Reading

    /// What spending sees for `transaction`: its parts, each a payment of its own with the part's
    /// amount and category (chosen by the user, so never sorted again), or the payment itself when
    /// it isn't split, or when the parts don't add up to its amount (which a bank update would
    /// have removed; never counting money twice or losing it matters more).
    public static func payments(for transaction: BankTransaction, split: TransactionSplit?) -> [BankTransaction] {
        guard let split, split.isValid(totalMinor: transaction.amountMinor) else { return [transaction] }
        return split.parts.enumerated().map { index, part in
            var payment = transaction
            payment.id = partID(parentID: transaction.id, number: index + 1)
            payment.amountMinor = part.amountMinor
            payment.category = part.category
            payment.userCategory = part.category
            payment.isExcludedFromSpending = transaction.isExcludedFromSpending || !part.countsInSpending
            return payment
        }
    }

    // MARK: Bank updates

    /// The split to keep after the bank sent the payment again with `newAmountMinor`: unchanged
    /// while the amount is the same, otherwise removed (with a note of the old amount for the
    /// payment's page). A note of an earlier removal stays until the user dismisses it.
    public func afterBankUpdate(oldAmountMinor: Int, newAmountMinor: Int) -> TransactionSplit {
        guard removedFromAmountMinor == nil, oldAmountMinor != newAmountMinor else { return self }
        return .removed(fromAmountMinor: oldAmountMinor)
    }

    /// A copy with part `number`'s category changed (a category change on a part's row).
    public func settingCategory(_ category: SpendCategory, ofPart number: Int) -> TransactionSplit {
        guard parts.indices.contains(number - 1) else { return self }
        var copy = self
        copy.parts[number - 1].categoryRaw = category.rawValue
        return copy
    }

    // MARK: Storage

    /// The split as stored on the payment (one optional column).
    public func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    /// Nil for no data, or data this version can't read.
    public static func decoded(from data: Data?) -> TransactionSplit? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(TransactionSplit.self, from: data)
    }
}
