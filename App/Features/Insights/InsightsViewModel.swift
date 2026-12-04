import Foundation
import Observation
import SharedModels

/// One month of spending: the total, how it compares with the same days of last month, where it
/// went (by category and by day) and how each budget is doing. Everything is computed on this
/// iPhone from the cached transactions.
@MainActor
@Observable
final class InsightsViewModel {
    private(set) var month: DateInterval
    private(set) var totalMinor = 0
    /// Last month over the same number of days (the whole month when looking at a past month).
    private(set) var previousTotalMinor = 0
    private(set) var byCategory: [CategorySpend] = []
    private(set) var daily: [DailySpend] = []
    private(set) var budgets: [BudgetStatus] = []
    private(set) var hasTransactions = false
    /// Subscriptions and other regular payments found in the last ~13 months of history.
    private(set) var recurring: [RecurringPayment] = []
    /// The six months ending with the one shown, oldest first.
    private(set) var trend: [MonthlySpend] = []
    /// Average of those months, leaving out the current month while it's still going.
    private(set) var trendAverageMinor: Int?
    /// Days with no spending in the month shown (finished days since DayLedger's first transaction).
    private(set) var noSpendDays: NoSpendDays?
    /// The current month's total if spending carries on at the same pace (nil for past months
    /// and in the first week).
    private(set) var projectedTotalMinor: Int?

    static let trendMonths = 6

    private let repository: TransactionRepository
    let settings: AppSettings
    private let calendar: Calendar
    private let now: () -> Date

    init(repository: TransactionRepository, settings: AppSettings,
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        self.repository = repository
        self.settings = settings
        self.calendar = calendar
        self.now = now
        month = SpendingInsights.month(containing: now(), calendar: calendar)
    }

    var isCurrentMonth: Bool { month.contains(now()) && now() < month.end }

    var canGoForward: Bool { !isCurrentMonth && month.start < now() }

    func showPreviousMonth() {
        month = SpendingInsights.previousMonth(before: month, calendar: calendar)
        reload()
    }

    func showNextMonth() {
        guard canGoForward else { return }
        month = SpendingInsights.nextMonth(after: month, calendar: calendar)
        reload()
    }

    func showCurrentMonth() {
        month = SpendingInsights.month(containing: now(), calendar: calendar)
        reload()
    }

    func reload() {
        let transactions = repository.transactions(from: month.start, to: month.end)
        hasTransactions = !transactions.isEmpty
        totalMinor = SpendingCalculator.netSpendMinor(transactions)
        byCategory = SpendingInsights.byCategory(transactions)
        daily = SpendingInsights.daily(transactions, in: month, now: now(), calendar: calendar)
        noSpendDays = repository.earliestTransactionDate().flatMap {
            SpendingInsights.noSpendDays(daily, since: $0, before: isCurrentMonth ? now() : nil, calendar: calendar)
        }

        let previous = SpendingInsights.previousMonth(before: month, calendar: calendar)
        let previousTransactions = repository.transactions(from: previous.start, to: previous.end)
        if isCurrentMonth {
            let daysSoFar = (calendar.dateComponents([.day], from: month.start, to: calendar.startOfDay(for: now())).day ?? 0) + 1
            previousTotalMinor = SpendingInsights.netSpendMinor(previousTransactions, firstDays: daysSoFar, of: previous, calendar: calendar)
        } else {
            previousTotalMinor = SpendingCalculator.netSpendMinor(previousTransactions)
        }

        projectedTotalMinor = isCurrentMonth
            ? SpendingInsights.projectedMonthEndMinor(spentMinor: totalMinor, month: month, now: now()) : nil

        budgets = BudgetCalculator.statuses(budgets: settings.categoryBudgets, spending: byCategory)

        var firstTrendMonth = month
        for _ in 1..<Self.trendMonths { firstTrendMonth = SpendingInsights.previousMonth(before: firstTrendMonth, calendar: calendar) }
        trend = SpendingInsights.monthly(repository.transactions(from: firstTrendMonth.start, to: month.end),
                                         count: Self.trendMonths, endingWith: month, calendar: calendar)
        trendAverageMinor = SpendingInsights.averageMinor(trend, excluding: isCurrentMonth ? month.start : nil)

        // Long enough to see a yearly payment twice.
        let historyStart = calendar.date(byAdding: .day, value: -400, to: now()) ?? now()
        recurring = RecurringPaymentDetector.detect(in: repository.transactions(from: historyStart, to: now().addingTimeInterval(86_400)),
                                                    now: now(), calendar: calendar)
    }

    var recurringMonthlyTotalMinor: Int {
        RecurringPaymentDetector.monthlyTotalMinor(recurring)
    }

    /// Replaces every budget (categories left out have none).
    func setBudgets(_ budgets: [SpendCategory: Int]) {
        settings.categoryBudgets = budgets.filter { $0.value > 0 }
        reload()
    }

    /// Change from the comparison period, as a fraction (0.1 is 10% more). Nil when last month
    /// had no spending to compare with.
    var changeFromPrevious: Double? {
        guard previousTotalMinor > 0 else { return nil }
        return Double(totalMinor - previousTotalMinor) / Double(previousTotalMinor)
    }
}
