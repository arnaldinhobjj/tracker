import Foundation

/// An amount typed in the history search: "12.99", "£12.99", ">50", "<5", ">=20" or "<= 9.99".
/// Matches the transaction's amount (money in or out).
public struct AmountQuery: Equatable, Sendable {
    public enum Comparison: Equatable, Sendable {
        case equal, greater, greaterOrEqual, less, lessOrEqual
    }

    public var comparison: Comparison
    public var amountMinor: Int

    public init(comparison: Comparison, amountMinor: Int) {
        self.comparison = comparison
        self.amountMinor = amountMinor
    }

    /// Nil when the text isn't an amount.
    public init?(_ text: String) {
        var rest = Substring(text.trimmingCharacters(in: .whitespaces))
        let prefixes: [(String, Comparison)] = [(">=", .greaterOrEqual), ("<=", .lessOrEqual), (">", .greater), ("<", .less)]
        comparison = .equal
        for (prefix, value) in prefixes where rest.hasPrefix(prefix) {
            comparison = value
            rest = rest.dropFirst(prefix.count)
            break
        }
        rest = Substring(rest.trimmingCharacters(in: .whitespaces))
        if rest.hasPrefix("£") { rest = rest.dropFirst() }
        let number = rest.replacingOccurrences(of: ",", with: "")
        // Digits with at most two decimal places.
        guard !number.isEmpty, number.range(of: #"^\d+(\.\d{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: number, locale: Locale(identifier: "en_GB")) else { return nil }
        amountMinor = NSDecimalNumber(decimal: value * 100).intValue
    }

    public func matches(_ transaction: BankTransaction) -> Bool {
        let amount = transaction.amountMinor
        switch comparison {
        case .equal: return amount == amountMinor
        case .greater: return amount > amountMinor
        case .greaterOrEqual: return amount >= amountMinor
        case .less: return amount < amountMinor
        case .lessOrEqual: return amount <= amountMinor
        }
    }
}
