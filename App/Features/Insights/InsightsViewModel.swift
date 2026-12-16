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
    /// The numbers shown, for the month the latest finished load was for (worked out off the main
    /// thread and kept in `InsightsCache`).
    private(set) var snapshot = InsightsSnapshot.empty
    /// A month is being worked out in the background (the previous numbers stay until it's done).
    private(set) var isLoading = false
    var totalMinor: Int { snapshot.totalMinor }
    /// Last month over the same number of days (the whole month when looking at a past month).
    var previousTotalMinor: Int { snapshot.previousTotalMinor }
    var byCategory: [CategorySpend] { snapshot.byCategory }
    /// Each category over the comparison period (the same days of last month, or the whole month
    /// before for a past month).
    var previousByCategory: [SpendCategory: Int] { snapshot.previousByCategory }
    var daily: [DailySpend] { snapshot.daily }
    var budgets: [BudgetStatus] { snapshot.budgets }
    var hasTransactions: Bool { snapshot.hasTransactions }
    /// Subscriptions and other regular payments found in the last ~13 months of history.
    var recurring: [RecurringPayment] { snapshot.recurring }
    /// Regular payments the user hid, so they can be shown again.
    var hiddenRecurring: [RecurringPayment] { snapshot.hiddenRecurring }
    /// The six months ending with the one shown, oldest first.
    var trend: [MonthlySpend] { snapshot.trend }
    /// Average of those months, leaving out the current month while it's still going.
    var trendAverageMinor: Int? { snapshot.trendAverageMinor }
    /// Days with no spending in the month shown (finished days since DayLedger's first transaction).
    var noSpendDays: NoSpendDays? { snapshot.noSpendDays }
    /// The current month's total if spending carries on at the same pace (nil for past months
    /// and in the first week).
    var projectedTotalMinor: Int? { snapshot.projectedTotalMinor }
    /// Where the month's money went, by merchant.
    var topMerchants: [MerchantSpend] { snapshot.topMerchants }
    /// The month's largest single purchases.
    var biggestPurchases: [BankTransaction] { snapshot.biggestPurchases }
    /// Income against spending in the month shown.
    var moneyInAndOut: MoneyInAndOut { snapshot.moneyInAndOut }
    /// Average spend on each day of the week over the last `weekdayWeeks` full weeks (not tied to
    /// the month shown).
    var weekdayAverages: [WeekdaySpend] { snapshot.weekdayAverages }
    /// Spending per day in the month shown (so far, for this month).
    var averagePerDayMinor: Int? { snapshot.averagePerDayMinor }
    /// This month's spending in categories without a budget.
    var unbudgetedMinor: Int { snapshot.unbudgetedMinor }
    /// Spending since the latest pay came in (not tied to the month shown).
    var sincePayday: PaydaySpend? { snapshot.sincePayday }
    /// The month's payments under £5.
    var smallPurchases: SmallPurchases { snapshot.smallPurchases }
    /// The month's payments at or over the large-payment amount (Settings → Notifications).
    var largePurchases: LargePurchases { snapshot.largePurchases }
    /// Merchants first paid in the month shown (none in the 400 days before it).
    var newMerchants: [MerchantSpend] { snapshot.newMerchants }
    /// The month's day with the most spending.
    var mostExpensiveDay: DailySpend? { snapshot.mostExpensiveDay }
    /// Merchants with the biggest rise against the comparison period.
    var merchantRises: [MerchantChange] { snapshot.merchantRises }

    /// Weekend against weekday spending in the month shown (finished days only).
    var weekendSplit: WeekendSplit? { snapshot.weekendSplit }
    /// The month's refunds.
    var refunds: Refunds { snapshot.refunds }
    /// The month's largest refund.
    var biggestRefund: BankTransaction? { snapshot.biggestRefund }
    /// The last seven days against the seven before (not tied to the month shown; nil until
    /// DayLedger's history covers both).
    var sevenDays: SevenDays? { snapshot.sevenDays }
    /// The month's average and largest payment, and the comparison period's.
    var paymentStats: PaymentStats? { snapshot.paymentStats }
    var previousPaymentStats: PaymentStats? { snapshot.previousPaymentStats }
    /// The same month last year (to the same day, for this month); nil when DayLedger's history
    /// doesn't reach back that far.
    var sameMonthLastYearMinor: Int? { snapshot.sameMonthLastYearMinor }
    /// The month's payments the bank still shows as pending.
    var pendingMinor: Int { snapshot.pendingMinor }
    /// The month's payments by part of the day (only ones the bank gave a time for).
    var timeOfDay: [TimeOfDaySpend] { snapshot.timeOfDay }
    /// Categories over budget that went over last month too.
    var overAgain: [SpendCategory] { snapshot.overAgain }
    /// The merchant paid most often in the month shown (at least twice).
    var mostFrequentMerchant: MerchantSpend? { snapshot.mostFrequentMerchant }
    /// Income and purchases over the comparison period.
    var previousIncomeMinor: Int { snapshot.previousIncomeMinor }
    var purchaseCount: Int { snapshot.purchaseCount }
    var previousPurchaseCount: Int { snapshot.previousPurchaseCount }
    /// Different merchants paid in the month, and in the comparison period.
    var merchantCount: Int { snapshot.merchantCount }
    var previousMerchantCount: Int { snapshot.previousMerchantCount }
    /// Days with spending in the month, of the days DayLedger knows about up to today.
    var spendingDays: (days: Int, of: Int)? { snapshot.spendingDays }
    /// The month's spending at merchants that aren't regular payments (nil without any regular
    /// payments).
    var outsideRegularMinor: Int? { snapshot.outsideRegularMinor }
    /// The day of the month with the most purchases (three or more, with purchases on more than
    /// one day).
    var busiestDay: DayPurchases? { snapshot.busiestDay }
    /// The month's cash withdrawals.
    var cash: CashWithdrawals { snapshot.cash }
    /// The longest run of no-spend days in the month shown (finished days since the first transaction).
    var longestNoSpendRun: Int { snapshot.longestNoSpendRun }
    /// This month's biggest category without a budget.
    var largestUnbudgeted: CategorySpend? { snapshot.largestUnbudgeted }
    /// When pay most likely comes in next, from the gaps between recent paydays (not tied to the
    /// month shown).
    var nextPayday: Date? { snapshot.nextPayday }

    /// Yearly payments due in the next 30 days (not hidden), soonest first.
    var yearlyRenewalsSoon: [RecurringPayment] { snapshot.yearlyRenewalsSoon }

    static let yearlyRenewalHistoryDays = InsightsSnapshot.yearlyRenewalHistoryDays
    static let paydayHistoryDays = InsightsSnapshot.paydayHistoryDays
    static let newMerchantHistoryDays = InsightsSnapshot.newMerchantHistoryDays
    static let trendMonths = InsightsSnapshot.trendMonths
    static let weekdayWeeks = InsightsSnapshot.weekdayWeeks

    private let repository: TransactionRepository
    let settings: AppSettings
    private let calendar: Calendar
    private let now: () -> Date
    private let cache: InsightsCache
    private let metrics: MetricsReporter
    /// Off in unit tests that check the numbers straight after `reload()`.
    private let computesOffMain: Bool
    /// Bumped by every `reload()`, so a background result that a newer reload overtook is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(repository: TransactionRepository, settings: AppSettings,
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init,
         cache: InsightsCache = InsightsCache(), metrics: MetricsReporter = .shared, computesOffMain: Bool = true) {
        self.repository = repository
        self.settings = settings
        self.calendar = calendar
        self.now = now
        self.cache = cache
        self.metrics = metrics
        self.computesOffMain = computesOffMain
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

    /// Shows the month's numbers: straight from the cache when nothing they depend on has
    /// changed, otherwise fetched here (the store lives on the main actor) and worked out off the
    /// main thread. The previous numbers stay on screen until the new ones are ready.
    func reload() {
        generation += 1
        let generation = generation
        let current = now()
        let key = cacheKey(now: current)
        if let cached = cache.snapshot(for: key) {
            loadTask = nil
            snapshot = cached
            isLoading = false
            metrics.insightsCacheHit()
            return
        }

        let signpost = metrics.beginInsightsLoad()
        let ranges = InsightsRanges(month: month, now: current, calendar: calendar)
        let window = ranges.window
        let input = InsightsInput(
            ranges: ranges, now: current, calendar: calendar,
            transactions: repository.transactions(from: window.start, to: window.end),
            earliest: repository.earliestTransactionDate(),
            budgets: settings.categoryBudgets,
            hiddenRegularPayments: settings.hiddenRegularPayments,
            largePaymentThresholdMinor: settings.largePaymentThresholdMinor
        )
        guard computesOffMain else {
            finish(InsightsSnapshot(computing: input), key: key, generation: generation, signpost: signpost)
            return
        }
        isLoading = true
        loadTask = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) { InsightsSnapshot(computing: input) }.value
            self?.finish(snapshot, key: key, generation: generation, signpost: signpost)
        }
    }

    /// Waits for a background load started by `reload()` (returns at once when there's none).
    func waitForReload() async {
        await loadTask?.value
    }

    private func finish(_ result: InsightsSnapshot, key: InsightsCacheKey, generation: Int, signpost: MetricsReporter.Signpost) {
        metrics.endInsightsLoad(signpost)
        cache.store(result, for: key)
        // A newer reload is on its way (another month, or changed data): it shows its own result.
        guard generation == self.generation else { return }
        snapshot = result
        isLoading = false
        loadTask = nil
    }

    /// What the numbers for the month shown depend on right now. Cheap: a count and one row.
    private func cacheKey(now current: Date) -> InsightsCacheKey {
        InsightsCacheKey(
            month: month,
            data: TransactionDataVersion(count: repository.countOlder(than: .distantFuture), latestUpdate: repository.latestUpdate()),
            now: current, calendar: calendar,
            budgets: settings.categoryBudgets,
            hiddenRegularPayments: settings.hiddenRegularPayments,
            largePaymentThresholdMinor: settings.largePaymentThresholdMinor,
            customCategoryIDs: CustomCategories.all.map(\.id)
        )
    }

    /// How much more (positive) or less a category is than over the comparison period. Nil when
    /// there was nothing in it then, or the difference is under £1.
    func changeMinor(for spend: CategorySpend) -> Int? {
        guard let before = previousByCategory[spend.category], before > 0 else { return nil }
        let change = spend.amountMinor - before
        return abs(change) < 100 ? nil : change
    }

    /// "£X a day" for the rest of this month; nil for past months or with nothing left.
    func dailyAllowanceMinor(for status: BudgetStatus) -> Int? {
        guard isCurrentMonth else { return nil }
        return BudgetCalculator.dailyAllowanceMinor(remainingMinor: status.remainingMinor, month: month, now: now(), calendar: calendar)
    }

    /// How far a budget is ahead of (positive) or behind an even pace through this month; nil
    /// for past months.
    func paceDifferenceMinor(for status: BudgetStatus) -> Int? {
        guard isCurrentMonth else { return nil }
        return BudgetCalculator.paceDifferenceMinor(status, month: month, now: now())
    }

    /// This calendar year to today, and last year to the same day.
    func yearSoFar() -> YearSoFar {
        let current = now()
        let thisYearStart = calendar.dateInterval(of: .year, for: current)?.start ?? current
        let lastYearStart = calendar.date(byAdding: .year, value: -1, to: thisYearStart) ?? thisYearStart
        let all = repository.transactions(from: lastYearStart, to: current.addingTimeInterval(1))
        let earliest = repository.earliestTransactionDate()
        return SpendingInsights.yearSoFar(thisYear: all.filter { $0.timestamp >= thisYearStart },
                                          lastYear: all.filter { $0.timestamp < thisYearStart },
                                          hasDataFromLastYear: earliest.map { $0 < thisYearStart } ?? false,
                                          now: current, calendar: calendar)
    }

    /// Regular payments still expected this month (from today on).
    var recurringStillToCome: [RecurringPayment] {
        RecurringPaymentDetector.stillToComeThisMonth(recurring, now: now(), calendar: calendar)
    }

    /// Whether a regular payment started recently.
    func isNew(_ payment: RecurringPayment) -> Bool { payment.isNew(now: now()) }

    /// Hides a payment that isn't regular or has stopped (shown again with `show`).
    func hide(_ payment: RecurringPayment) {
        settings.hiddenRegularPayments.insert(payment.id)
        settings.renewalReminders.remove(payment.id)
        reload()
    }

    func show(_ payment: RecurringPayment) {
        settings.hiddenRegularPayments.remove(payment.id)
        reload()
    }

    var recurringYearlyTotalMinor: Int { RecurringPaymentDetector.yearlyTotalMinor(recurring) }

    var recurringMonthlyTotalMinor: Int {
        RecurringPaymentDetector.monthlyTotalMinor(recurring)
    }

    /// Regular payments as a share of the usual month's spending (the six-month average); nil
    /// without an average.
    var recurringShareOfSpending: Double? {
        guard let average = trendAverageMinor, average > 0, recurringMonthlyTotalMinor > 0 else { return nil }
        return min(1, Double(recurringMonthlyTotalMinor) / Double(average))
    }

    /// The highest and lowest finished month of the six shown.
    var trendRange: MonthRange? {
        SpendingInsights.monthRange(trend, excluding: isCurrentMonth ? month.start : nil)
    }

    /// Each category's average spending over the last three full months, rounded up to £5: a
    /// starting point for budgets, worked out on this iPhone.
    func averageBudgets() -> [SpendCategory: Int] {
        let thisMonth = SpendingInsights.month(containing: now(), calendar: calendar)
        var start = thisMonth
        for _ in 0..<Self.averageBudgetMonths { start = SpendingInsights.previousMonth(before: start, calendar: calendar) }
        return BudgetCalculator.averageBudgets(from: repository.transactions(from: start.start, to: thisMonth.start),
                                               before: thisMonth, months: Self.averageBudgetMonths, calendar: calendar)
    }

    static let averageBudgetMonths = 3

    /// When DayLedger's history starts (its first transaction).
    var earliestTransactionDate: Date? { repository.earliestTransactionDate() }

    /// Replaces every budget (categories left out have none).
    func setBudgets(_ budgets: [SpendCategory: Int]) {
        settings.categoryBudgets = budgets.filter { $0.value > 0 }
        reload()
    }

    /// Change from the same month last year, as a fraction; nil without spending then to compare.
    var changeFromLastYear: Double? {
        guard let lastYear = sameMonthLastYearMinor, lastYear > 0 else { return nil }
        return Double(totalMinor - lastYear) / Double(lastYear)
    }

    /// Where the budgeted categories are heading against their budgets by the end of this month
    /// (positive when over); nil for past months, in the first week or without budgets.
    var projectedAgainstBudgetsMinor: Int? {
        guard isCurrentMonth else { return nil }
        return BudgetCalculator.projectedAgainstBudgetsMinor(budgets, month: month, now: now())
    }

    /// Money in against the comparison period (positive when more). Nil without income then, or
    /// within £1.
    var incomeChangeMinor: Int? {
        SpendingInsights.changeMinor(current: moneyInAndOut.inMinor, previous: previousIncomeMinor)
    }

    /// Purchases against the comparison period. Nil without any then, or the same number.
    var purchaseCountChange: Int? {
        SpendingInsights.changeMinor(current: purchaseCount, previous: previousPurchaseCount, minimum: 1)
    }

    /// Merchants paid against the comparison period. Nil without any then, or the same number.
    var merchantCountChange: Int? {
        SpendingInsights.changeMinor(current: merchantCount, previous: previousMerchantCount, minimum: 1)
    }

    /// Spending per day on the month's days with spending (two or more of them).
    var averagePerSpendingDayMinor: Int? { SpendingInsights.averagePerSpendingDayMinor(daily) }

    /// The budget furthest over its limit, once two or more are over.
    var mostOver: BudgetStatus? { BudgetCalculator.mostOver(budgets) }

    /// The budget with the most left this month.
    var mostLeft: BudgetStatus? { BudgetCalculator.mostLeft(budgets) }

    /// The top category's share of the month's spending, among two or more categories.
    var topCategoryShare: TopCategoryShare? { SpendingInsights.topCategoryShare(byCategory, totalMinor: totalMinor) }

    /// The top merchant's share of the month's spending, as a whole percentage.
    var topMerchantSharePercent: Int? {
        guard topMerchants.count > 1, let top = topMerchants.first else { return nil }
        return SpendingInsights.sharePercent(top.amountMinor, of: totalMinor)
    }

    /// Categories with spending over the comparison period and none in the month shown.
    var quietCategories: [SpendCategory] {
        SpendingInsights.quietCategories(current: byCategory, previous: previousByCategory)
    }

    /// Finished months in a row, up to the latest, with more spending than the one before.
    var risingMonths: Int {
        SpendingInsights.risingMonths(isCurrentMonth ? Array(trend.dropLast()) : trend)
    }

    /// The share of this month's spending in categories with a budget.
    var budgetedSharePercent: Int? {
        BudgetCalculator.budgetedSharePercent(budgets: settings.categoryBudgets, spending: byCategory)
    }

    /// How far over their limits over-budget categories are, together.
    var totalOverMinor: Int { BudgetCalculator.totalOverMinor(budgets) }

    /// The budget nearest its limit without being over.
    var closestToLimit: BudgetStatus? { BudgetCalculator.closestToLimit(budgets) }

    /// Regular payments expected in the next seven days.
    var recurringNextSevenDays: [RecurringPayment] { RecurringPaymentDetector.upcoming(recurring, now: now(), calendar: calendar) }

    /// Budgets not over their limit.
    var budgetsUnder: Int { BudgetCalculator.underCount(budgets) }

    /// The regular payment that costs the most a year.
    var mostExpensiveRecurring: RecurringPayment? { RecurringPaymentDetector.mostExpensive(recurring) }

    /// Regular payments later than their schedule allows: they may have been cancelled.
    var recurringMayHaveStopped: [RecurringPayment] {
        RecurringPaymentDetector.mayHaveStopped(recurring, now: now(), calendar: calendar)
    }

    /// Where this month is heading against a usual month (the six-month average; positive when
    /// more); nil without a projection or an average.
    var projectedAgainstAverageMinor: Int? {
        SpendingInsights.projectedAgainstAverageMinor(projectedMinor: projectedTotalMinor, averageMinor: trendAverageMinor)
    }

    /// The category up most against the comparison period.
    var biggestCategoryRise: CategoryChange? {
        SpendingInsights.biggestCategoryRise(current: byCategory, previous: previousByCategory)
    }

    /// This month's budgets with nothing spent yet (only for the current month: a past month's
    /// unused budget isn't something to act on).
    var unusedBudgets: [BudgetStatus] {
        isCurrentMonth ? BudgetCalculator.unused(budgets) : []
    }

    /// What the regular payments that may have stopped cost a year.
    var mayHaveStoppedYearlyMinor: Int {
        RecurringPaymentDetector.yearlyTotalMinor(recurringMayHaveStopped)
    }

    /// Change from the comparison period, as a fraction (0.1 is 10% more). Nil when last month
    /// had no spending to compare with.
    var changeFromPrevious: Double? {
        guard previousTotalMinor > 0 else { return nil }
        return Double(totalMinor - previousTotalMinor) / Double(previousTotalMinor)
    }
}
