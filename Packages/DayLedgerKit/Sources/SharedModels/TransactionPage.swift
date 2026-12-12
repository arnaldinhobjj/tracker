import Foundation

/// The links that open DayLedger on a screen: the ones the widget emits.
public enum TransactionLink {
    /// Where a link leads.
    public enum Target: Equatable, Sendable {
        /// The Today tab.
        case today
        /// One transaction's page (on top of Today).
        case transaction(id: String)
    }

    public static let scheme = "dayledger"
    public static let todayHost = "today"
    public static let transactionParameter = "transaction"

    /// `dayledger://today` leads to Today and `dayledger://today?transaction=<id>` to that
    /// transaction. Nil for any other URL (sign-in callbacks, for example).
    public static func target(for url: URL) -> Target? {
        guard url.scheme?.lowercased() == scheme, url.host?.lowercased() == todayHost else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let id = items.first(where: { $0.name == transactionParameter })?.value, !id.isEmpty {
            return .transaction(id: id)
        }
        return .today
    }
}

extension SpendingInsights {
    /// How many earlier payments a transaction's page lists.
    public static let pastPaymentsLimit = 5

    /// The merchant's latest transactions before this one, newest first. `others` are the
    /// merchant's other transactions (this one is left out if it is among them).
    public static func pastPayments(before transaction: BankTransaction, others: [BankTransaction],
                                    limit: Int = pastPaymentsLimit) -> [BankTransaction] {
        let earlier = others
            .filter { $0.id != transaction.id && $0.timestamp <= transaction.timestamp }
            .sorted { $0.timestamp != $1.timestamp ? $0.timestamp > $1.timestamp : $0.id < $1.id }
        return Array(earlier.prefix(max(0, limit)))
    }
}
