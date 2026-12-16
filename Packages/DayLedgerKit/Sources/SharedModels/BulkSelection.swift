import Foundation

/// The payments picked in All transactions' Select mode, for changing many at once.
///
/// Only payments on screen can be picked: when the list changes (a search, a filter, a reload),
/// `keepOnly(shown:)` drops the ones that are no longer shown, so an action never reaches a payment
/// the user can't see.
public struct BulkSelection: Equatable, Sendable {
    public private(set) var ids: Set<String> = []

    public init(_ ids: Set<String> = []) {
        self.ids = ids
    }

    public var count: Int { ids.count }
    public var isEmpty: Bool { ids.isEmpty }

    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Picks the payment, or un-picks it if it was picked.
    public mutating func toggle(_ id: String) {
        if ids.remove(id) == nil { ids.insert(id) }
    }

    /// Whether every shown payment is picked (false when nothing is shown).
    public func containsAll(_ shown: [String]) -> Bool {
        !shown.isEmpty && shown.allSatisfy(ids.contains)
    }

    /// "Select all shown", or, when they all are already, clears the selection.
    public mutating func toggleAll(_ shown: [String]) {
        ids = containsAll(shown) ? [] : Set(shown)
    }

    public mutating func keepOnly(shown: [String]) {
        ids.formIntersection(shown)
    }

    public mutating func removeAll() {
        ids = []
    }

    /// The picked payments, in the order they are shown.
    public func picked(from transactions: [BankTransaction]) -> [BankTransaction] {
        transactions.filter { ids.contains($0.id) }
    }

    /// The merchants of the picked payments as the bank names them (what category rules match),
    /// once each, in the order they are first shown.
    public func merchants(from transactions: [BankTransaction]) -> [String] {
        var seen = Set<String>()
        return picked(from: transactions).map(\.merchant).filter { seen.insert($0).inserted }
    }
}
