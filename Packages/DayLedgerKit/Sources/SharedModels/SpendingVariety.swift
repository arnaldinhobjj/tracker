import Foundation

extension BudgetCalculator {
    /// The budget with the most left to spend, among two or more set budgets (over-budget ones
    /// left out; on a tie, the first category).
    public static func mostLeft(_ statuses: [BudgetStatus]) -> BudgetStatus? {
        let set = statuses.filter { $0.limitMinor > 0 }
        guard set.count >= 2 else { return nil }
        return set.filter { $0.remainingMinor > 0 }
            .max { $0.remainingMinor != $1.remainingMinor ? $0.remainingMinor < $1.remainingMinor : $0.category.rawValue > $1.category.rawValue }
    }
}

extension RecurringPaymentDetector {
    /// The payment that costs least a year, among two or more (on a tie, the first by name).
    public static func cheapest(_ payments: [RecurringPayment]) -> RecurringPayment? {
        guard payments.count >= 2 else { return nil }
        return payments.min {
            $0.yearlyCostMinor != $1.yearlyCostMinor ? $0.yearlyCostMinor < $1.yearlyCostMinor : $0.merchant < $1.merchant
        }
    }
}

extension CSVExport {
    public static let cashWithdrawalsHeader = ["Date", "Description", "Amount", "Currency"]

    /// Cash withdrawals counted in spending, oldest first.
    public static func cashWithdrawals(_ transactions: [BankTransaction], timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter { SpendingCalculator.isSpend($0) && $0.category == .cash }
            .sorted { $0.timestamp < $1.timestamp }
            .map { [day($0.timestamp, timeZone), text($0.merchant), decimal($0.amountMinor), $0.currency] }
        return document([cashWithdrawalsHeader] + rows)
    }
}
