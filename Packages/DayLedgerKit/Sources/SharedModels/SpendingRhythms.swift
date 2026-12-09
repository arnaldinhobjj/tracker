import Foundation

/// How many of the months DayLedger knows about had spending.
public struct MonthsWithSpending: Hashable, Sendable {
    public var count: Int
    /// Months counted: from the month of the first transaction on.
    public var of: Int

    public init(count: Int, of: Int) {
        self.count = count
        self.of = of
    }
}

extension SpendingInsights {
    /// The earliest purchase the bank gave a time for (a date alone says nothing about when in
    /// the day). Nil without one.
    public static func firstPurchase(_ transactions: [BankTransaction]) -> BankTransaction? {
        transactions.filter { $0.hasTime && SpendingCalculator.isSpend($0) }.min { $0.timestamp < $1.timestamp }
    }

    /// Payments counted in spending (refunds aren't purchases).
    public static func purchaseCount(_ transactions: [BankTransaction]) -> Int {
        transactions.filter(SpendingCalculator.isSpend).count
    }

    /// `current` minus `previous`. Nil when there was nothing before to compare with, or the
    /// difference is under `minimum` (£1 by default for amounts).
    public static func changeMinor(current: Int, previous: Int, minimum: Int = 100) -> Int? {
        guard previous > 0 else { return nil }
        let change = current - previous
        return abs(change) < minimum ? nil : change
    }

    /// Of `months` (each month's start and net spend), how many had spending, counting only months
    /// from the one `firstKnown` falls in (earlier months are unknown, not empty). Nil without any.
    public static func monthsWithSpending(_ months: [(start: Date, amountMinor: Int)], firstKnown: Date?,
                                          calendar: Calendar = .current) -> MonthsWithSpending? {
        guard let firstKnown else { return nil }
        let firstMonth = month(containing: firstKnown, calendar: calendar).start
        let known = months.filter { $0.start >= firstMonth }
        guard !known.isEmpty else { return nil }
        return MonthsWithSpending(count: known.filter { $0.amountMinor > 0 }.count, of: known.count)
    }

    /// The most days between two payments in a row (days with a payment, so two on one day count
    /// once). Nil with fewer than two days.
    public static func longestGapDays(_ transactions: [BankTransaction], calendar: Calendar = .current) -> Int? {
        let days = Set(transactions.filter(SpendingCalculator.isSpend).map { calendar.startOfDay(for: $0.timestamp) }).sorted()
        guard days.count >= 2 else { return nil }
        return zip(days, days.dropFirst()).compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }.max()
    }
}

extension BudgetCalculator {
    /// Budgets not over their limit.
    public static func underCount(_ statuses: [BudgetStatus]) -> Int {
        statuses.filter { $0.level != .over }.count
    }
}

extension RecurringPaymentDetector {
    /// The payment costing the most a year (ties go to the merchant first alphabetically). Nil
    /// with fewer than two payments: one is trivially the most expensive.
    public static func mostExpensive(_ payments: [RecurringPayment]) -> RecurringPayment? {
        guard payments.count >= 2 else { return nil }
        return payments.min {
            $0.yearlyCostMinor != $1.yearlyCostMinor ? $0.yearlyCostMinor > $1.yearlyCostMinor : $0.merchant < $1.merchant
        }
    }
}

extension CSVExport {
    public static let refundsHeader = ["Date", "Merchant", "Amount", "Currency", "Category"]

    /// Refunds (money back from a purchase, counted against spending), oldest first.
    public static func refunds(_ transactions: [BankTransaction], timeZone: TimeZone = .current) -> String {
        let rows = transactions
            .filter(SpendingCalculator.isRefund)
            .sorted { $0.timestamp < $1.timestamp }
            .map { transaction in
                [
                    day(transaction.timestamp, timeZone),
                    text(transaction.merchant),
                    decimal(transaction.amountMinor),
                    transaction.currency,
                    transaction.category.displayName,
                ]
            }
        return document([refundsHeader] + rows)
    }
}
