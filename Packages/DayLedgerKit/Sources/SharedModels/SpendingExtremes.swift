import Foundation

/// The category with the most spending and its share of the whole, as a whole percentage.
public struct TopCategoryShare: Hashable, Sendable {
    public var category: SpendCategory
    public var percent: Int

    public init(category: SpendCategory, percent: Int) {
        self.category = category
        self.percent = percent
    }
}

/// How many regular payments fall in a group, and what they cost a month together.
public struct RegularPaymentGroup: Hashable, Sendable {
    public var count: Int
    public var monthlyMinor: Int

    public init(count: Int, monthlyMinor: Int) {
        self.count = count
        self.monthlyMinor = monthlyMinor
    }
}

extension SpendingInsights {
    /// The smallest payment counted in spending, among two or more, when it's less than the
    /// largest (on a tie, the newest). Nil otherwise.
    public static func smallestPurchase(_ transactions: [BankTransaction]) -> BankTransaction? {
        let purchases = transactions.filter(SpendingCalculator.isSpend)
        guard purchases.count >= 2,
              let smallest = purchases.min(by: { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.timestamp > $1.timestamp }),
              let largest = purchases.map(\.amountMinor).max(), smallest.amountMinor < largest else { return nil }
        return smallest
    }

    /// The top category's share of `totalMinor`, among two or more categories with spending.
    /// `byCategory` is largest first, as `byCategory(_:)` gives it.
    public static func topCategoryShare(_ byCategory: [CategorySpend], totalMinor: Int) -> TopCategoryShare? {
        guard byCategory.count >= 2, let top = byCategory.first,
              let percent = sharePercent(top.amountMinor, of: totalMinor) else { return nil }
        return TopCategoryShare(category: top.category, percent: percent)
    }
}

extension RecurringPaymentDetector {
    /// The payments in Subscriptions and what they cost a month, once there are two or more.
    public static func subscriptions(_ payments: [RecurringPayment]) -> RegularPaymentGroup? {
        let subscriptions = payments.filter { $0.category == .subscriptions }
        guard subscriptions.count >= 2 else { return nil }
        return RegularPaymentGroup(count: subscriptions.count, monthlyMinor: monthlyTotalMinor(subscriptions))
    }
}

extension CSVExport {
    public static let smallPurchasesHeader = ["Date", "Description", "Category", "Amount", "Currency"]

    /// Payments counted in spending under `limitMinor` (£5 by default), oldest first.
    public static func smallPurchases(_ transactions: [BankTransaction],
                                      under limitMinor: Int = SpendingInsights.smallPurchaseLimitMinor,
                                      timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { SpendingCalculator.isSpend($0) && $0.amountMinor < limitMinor }
            .sorted { $0.timestamp < $1.timestamp }
            .map { [day($0.timestamp, timeZone), text($0.merchant), text($0.category.displayName),
                    decimal($0.amountMinor), $0.currency] }
        return document([smallPurchasesHeader] + rows)
    }
}
