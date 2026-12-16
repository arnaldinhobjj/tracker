import Foundation

/// Accounts the user left out of spending (Settings → Bank accounts → "Count in spending" off, for
/// a joint account, a business account or savings). Their payments stay in history and their
/// balances stay on the Balances card, but they don't count in totals, budgets, widgets or AI.
///
/// The app applies this in one place: every payment the transaction repository reads from such an
/// account comes out with "Count in spending" off (`applied(to:)`), so everything that counts
/// spending leaves it out and every list still shows it.
///
/// Kept on this iPhone in the app's defaults (`storageKey`).
public struct AccountScope: Equatable, Sendable {
    public static let storageKey = "accounts.leftOutOfSpending"

    public private(set) var excludedAccountIDs: Set<String>

    public init(excludedAccountIDs: Set<String> = []) {
        self.excludedAccountIDs = excludedAccountIDs
    }

    public func counts(accountID: String) -> Bool {
        !excludedAccountIDs.contains(accountID)
    }

    public mutating func setCounts(_ counts: Bool, accountID: String) {
        if counts { excludedAccountIDs.remove(accountID) } else { excludedAccountIDs.insert(accountID) }
    }

    /// The payment as spending should see it: from a left-out account, it doesn't count.
    public func applied(to transaction: BankTransaction) -> BankTransaction {
        guard !transaction.isExcludedFromSpending, excludedAccountIDs.contains(transaction.accountID) else { return transaction }
        var scoped = transaction
        scoped.isExcludedFromSpending = true
        return scoped
    }

    // MARK: By account

    /// Spending per account for This month's "By account" list: the net spend of each account
    /// that counts, largest first, and the accounts left out (whatever they spent).
    public struct AccountSpend: Equatable, Sendable, Identifiable {
        public var id: String { accountID }
        public let accountID: String
        public let spentMinor: Int
        public let isLeftOut: Bool
    }

    public func spendingByAccount(_ transactions: [BankTransaction]) -> [AccountSpend] {
        let byAccount = Dictionary(grouping: transactions, by: \.accountID)
        return byAccount.compactMap { accountID, payments -> AccountSpend? in
            if excludedAccountIDs.contains(accountID) {
                return AccountSpend(accountID: accountID, spentMinor: 0, isLeftOut: true)
            }
            let spent = SpendingCalculator.netSpendMinor(payments)
            return spent > 0 ? AccountSpend(accountID: accountID, spentMinor: spent, isLeftOut: false) : nil
        }
        .sorted { lhs, rhs in
            if lhs.isLeftOut != rhs.isLeftOut { return !lhs.isLeftOut }
            if lhs.spentMinor != rhs.spentMinor { return lhs.spentMinor > rhs.spentMinor }
            return lhs.accountID < rhs.accountID
        }
    }

    // MARK: Storage

    public static func read(from defaults: UserDefaults) -> AccountScope {
        AccountScope(excludedAccountIDs: Set(defaults.stringArray(forKey: storageKey) ?? []))
    }

    public func write(to defaults: UserDefaults) {
        if excludedAccountIDs.isEmpty {
            defaults.removeObject(forKey: Self.storageKey)
        } else {
            defaults.set(excludedAccountIDs.sorted(), forKey: Self.storageKey)
        }
    }
}
