import Foundation

/// Payments at or over an amount: how many, and what they came to.
public struct LargePurchases: Hashable, Sendable {
    public var count: Int
    public var totalMinor: Int

    public init(count: Int, totalMinor: Int) {
        self.count = count
        self.totalMinor = totalMinor
    }
}

extension SpendingInsights {
    /// Payments counted in spending of at least `minimumMinor` (refunds aren't taken off).
    public static func largePurchases(_ transactions: [BankTransaction], atLeast minimumMinor: Int) -> LargePurchases {
        let large = transactions.filter { SpendingCalculator.isSpend($0) && $0.amountMinor >= max(1, minimumMinor) }
        return LargePurchases(count: large.count, totalMinor: large.reduce(0) { $0 + $1.amountMinor })
    }
}

extension CSVExport {
    public static let biggestPurchasesHeader = ["Date", "Merchant", "Category", "Amount", "Currency"]

    /// The `limit` largest payments counted in spending (20 by default), largest first.
    public static func biggestPurchases(_ transactions: [BankTransaction], limit: Int = 20,
                                        timeZone: TimeZone = .current) -> String {
        let rows = SpendingInsights.biggestPurchases(transactions, limit: limit)
            .map { [day($0.timestamp, timeZone), text($0.merchant), text($0.category.displayName),
                    decimal($0.amountMinor), $0.currency] }
        return document([biggestPurchasesHeader] + rows)
    }
}
