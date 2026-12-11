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
    /// Each category over the comparison period (the same days of last month, or the whole month
    /// before for a past month).
    private(set) var previousByCategory: [SpendCategory: Int] = [:]
    private(set) var daily: [DailySpend] = []
    private(set) var budgets: [BudgetStatus] = []
    private(set) var hasTransactions = false
    /// Subscriptions and other regular payments found in the last ~13 months of history.
    private(set) var recurring: [RecurringPayment] = []
    /// Regular payments the user hid, so they can be shown again.
    private(set) var hiddenRecurring: [RecurringPayment] = []
    /// The six months ending with the one shown, oldest first.
    private(set) var trend: [MonthlySpend] = []
    /// Average of those months, leaving out the current month while it's still going.
    private(set) var trendAverageMinor: Int?
    /// Days with no spending in the month shown (finished days since DayLedger's first transaction).
    private(set) var noSpendDays: NoSpendDays?
    /// The current month's total if spending carries on at the same pace (nil for past months
    /// and in the first week).
    private(set) var projectedTotalMinor: Int?
    /// Where the month's money went, by merchant.
    private(set) var topMerchants: [MerchantSpend] = []
    /// The month's largest single purchases.
    private(set) var biggestPurchases: [BankTransaction] = []
    /// Income against spending in the month shown.
    private(set) var moneyInAndOut = MoneyInAndOut(inMinor: 0, outMinor: 0)
    /// Average spend on each day of the week over the last `weekdayWeeks` full weeks (not tied to
    /// the month shown).
    private(set) var weekdayAverages: [WeekdaySpend] = []
    /// Spending per day in the month shown (so far, for this month).
    private(set) var averagePerDayMinor: Int?
    /// This month's spending in categories without a budget.
    private(set) var unbudgetedMinor = 0
    /// Spending since the latest pay came in (not tied to the month shown).
    private(set) var sincePayday: PaydaySpend?
    /// The month's payments under £5.
    private(set) var smallPurchases = SmallPurchases(count: 0, totalMinor: 0)
    /// The month's payments at or over the large-payment amount (Settings → Notifications).
    private(set) var largePurchases = LargePurchases(count: 0, totalMinor: 0)
    /// Merchants first paid in the month shown (none in the 400 days before it).
    private(set) var newMerchants: [MerchantSpend] = []
    /// The month's day with the most spending.
    private(set) var mostExpensiveDay: DailySpend?
    /// Merchants with the biggest rise against the comparison period.
    private(set) var merchantRises: [MerchantChange] = []

    /// Weekend against weekday spending in the month shown (finished days only).
    private(set) var weekendSplit: WeekendSplit?
    /// The month's refunds.
    private(set) var refunds = Refunds(count: 0, totalMinor: 0)
    /// The month's largest refund.
    private(set) var biggestRefund: BankTransaction?
    /// The last seven days against the seven before (not tied to the month shown; nil until
    /// DayLedger's history covers both).
    private(set) var sevenDays: SevenDays?
    /// The month's average and largest payment, and the comparison period's.
    private(set) var paymentStats: PaymentStats?
    private(set) var previousPaymentStats: PaymentStats?
    /// The same month last year (to the same day, for this month); nil when DayLedger's history
    /// doesn't reach back that far.
    private(set) var sameMonthLastYearMinor: Int?
    /// The month's payments the bank still shows as pending.
    private(set) var pendingMinor = 0
    /// The month's payments by part of the day (only ones the bank gave a time for).
    private(set) var timeOfDay: [TimeOfDaySpend] = []
    /// Categories over budget that went over last month too.
    private(set) var overAgain: [SpendCategory] = []
    /// The merchant paid most often in the month shown (at least twice).
    private(set) var mostFrequentMerchant: MerchantSpend?
    /// Income and purchases over the comparison period.
    private(set) var previousIncomeMinor = 0
    private(set) var purchaseCount = 0
    private(set) var previousPurchaseCount = 0
    /// Different merchants paid in the month, and in the comparison period.
    private(set) var merchantCount = 0
    private(set) var previousMerchantCount = 0
    /// Days with spending in the month, of the days DayLedger knows about up to today.
    private(set) var spendingDays: (days: Int, of: Int)?
    /// The month's spending at merchants that aren't regular payments (nil without any regular
    /// payments).
    private(set) var outsideRegularMinor: Int?
    /// The day of the month with the most purchases (three or more, with purchases on more than
    /// one day).
    private(set) var busiestDay: DayPurchases?
    /// The month's cash withdrawals.
    private(set) var cash = CashWithdrawals(count: 0, totalMinor: 0)
    /// The longest run of no-spend days in the month shown (finished days since the first transaction).
    private(set) var longestNoSpendRun = 0
    /// This month's biggest category without a budget.
    private(set) var largestUnbudgeted: CategorySpend?
    /// When pay most likely comes in next, from the gaps between recent paydays (not tied to the
    /// month shown).
    private(set) var nextPayday: Date?

    /// Yearly payments due in the next 30 days (not hidden), soonest first.
    private(set) var yearlyRenewalsSoon: [RecurringPayment] = []

    /// A yearly payment due soon was last paid about a year ago and before that about two: the
    /// usual 400 days of history can't see both.
    static let yearlyRenewalHistoryDays = 760

    /// Long enough to see four monthly paydays.
    static let paydayHistoryDays = 130

    static let newMerchantHistoryDays = 400

    static let trendMonths = 6
    static let weekdayWeeks = 8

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
        topMerchants = SpendingInsights.topMerchants(transactions)
        mostFrequentMerchant = SpendingInsights.mostFrequentMerchant(transactions)
        timeOfDay = SpendingInsights.byTimeOfDay(transactions, calendar: calendar)
        biggestPurchases = SpendingInsights.biggestPurchases(transactions)
        moneyInAndOut = SpendingInsights.moneyInAndOut(transactions)
        daily = SpendingInsights.daily(transactions, in: month, now: now(), calendar: calendar)
        noSpendDays = repository.earliestTransactionDate().flatMap {
            SpendingInsights.noSpendDays(daily, since: $0, before: isCurrentMonth ? now() : nil, calendar: calendar)
        }
        longestNoSpendRun = repository.earliestTransactionDate().map {
            SpendingInsights.longestNoSpendRun(daily, since: $0, before: isCurrentMonth ? now() : nil, calendar: calendar)
        } ?? 0
        cash = SpendingInsights.cashWithdrawals(transactions)
        busiestDay = SpendingInsights.busiestDay(transactions, calendar: calendar)
        spendingDays = repository.earliestTransactionDate().flatMap {
            SpendingInsights.spendingDays(daily, since: $0, through: isCurrentMonth ? now() : nil, calendar: calendar)
        }

        let previous = SpendingInsights.previousMonth(before: month, calendar: calendar)
        let previousTransactions = repository.transactions(from: previous.start, to: previous.end)
        let comparison: [BankTransaction]
        if isCurrentMonth {
            let daysSoFar = (calendar.dateComponents([.day], from: month.start, to: calendar.startOfDay(for: now())).day ?? 0) + 1
            comparison = SpendingInsights.transactions(previousTransactions, firstDays: daysSoFar, of: previous, calendar: calendar)
        } else {
            comparison = previousTransactions
        }
        previousTotalMinor = SpendingCalculator.netSpendMinor(comparison)
        pendingMinor = SpendingInsights.pendingSpendMinor(transactions)
        let daysShown = isCurrentMonth
            ? (calendar.dateComponents([.day], from: month.start, to: calendar.startOfDay(for: now())).day ?? 0) + 1 : nil
        if let lastYearStart = calendar.date(byAdding: .year, value: -1, to: month.start) {
            let lastYear = SpendingInsights.month(containing: lastYearStart, calendar: calendar)
            sameMonthLastYearMinor = SpendingInsights.sameMonthLastYearMinor(
                repository.transactions(from: lastYear.start, to: lastYear.end), month: month, firstDays: daysShown,
                earliest: repository.earliestTransactionDate(), calendar: calendar)
        } else {
            sameMonthLastYearMinor = nil
        }
        previousByCategory = Dictionary(SpendingInsights.byCategory(comparison).map { ($0.category, $0.amountMinor) },
                                        uniquingKeysWith: +)
        merchantRises = SpendingInsights.merchantRises(current: transactions, previous: comparison)
        smallPurchases = SpendingInsights.smallPurchases(transactions)
        largePurchases = SpendingInsights.largePurchases(transactions, atLeast: settings.largePaymentThresholdMinor)
        mostExpensiveDay = SpendingInsights.mostExpensiveDay(daily)
        let earliest = repository.earliestTransactionDate()
        let finishedDays = isCurrentMonth ? daily.filter { $0.day < calendar.startOfDay(for: now()) } : daily
        weekendSplit = SpendingInsights.weekendSplit(finishedDays, since: earliest, calendar: calendar)
        refunds = SpendingInsights.refunds(transactions)
        biggestRefund = SpendingInsights.biggestRefund(transactions)
        paymentStats = SpendingCalculator.paymentStats(transactions)
        previousPaymentStats = SpendingCalculator.paymentStats(comparison)
        previousIncomeMinor = SpendingInsights.moneyInAndOut(comparison).inMinor
        purchaseCount = SpendingInsights.purchaseCount(transactions)
        previousPurchaseCount = SpendingInsights.purchaseCount(comparison)
        merchantCount = SpendingInsights.merchantCount(transactions)
        previousMerchantCount = SpendingInsights.merchantCount(comparison)
        if let historyStart = calendar.date(byAdding: .day, value: -Self.newMerchantHistoryDays, to: month.start) {
            newMerchants = SpendingInsights.newMerchants(transactions, earlier: repository.transactions(from: historyStart, to: month.start),
                                                         hasEarlierHistory: earliest.map { $0 < month.start } ?? false)
        } else {
            newMerchants = []
        }
        let current = now()
        if let paydayStart = calendar.date(byAdding: .day, value: -SpendingInsights.paydayLookbackDays, to: calendar.startOfDay(for: current)) {
            sincePayday = SpendingInsights.sincePayday(repository.transactions(from: paydayStart, to: current.addingTimeInterval(1)),
                                                       now: current, calendar: calendar)
        } else {
            sincePayday = nil
        }
        if let fortnightStart = calendar.date(byAdding: .day, value: -13, to: calendar.startOfDay(for: current)) {
            sevenDays = SpendingInsights.sevenDays(repository.transactions(from: fortnightStart, to: current.addingTimeInterval(1)),
                                                   now: current, firstDay: earliest, calendar: calendar)
        } else {
            sevenDays = nil
        }
        if let historyStart = calendar.date(byAdding: .day, value: -Self.paydayHistoryDays, to: calendar.startOfDay(for: current)) {
            nextPayday = SpendingInsights.nextPayday(repository.transactions(from: historyStart, to: current.addingTimeInterval(1)),
                                                     now: current, calendar: calendar)
        } else {
            nextPayday = nil
        }

        projectedTotalMinor = isCurrentMonth
            ? SpendingInsights.projectedMonthEndMinor(spentMinor: totalMinor, month: month, now: now()) : nil

        budgets = BudgetCalculator.statuses(budgets: settings.categoryBudgets, spending: byCategory)
        unbudgetedMinor = BudgetCalculator.unbudgetedSpendMinor(budgets: settings.categoryBudgets, spending: byCategory)
        largestUnbudgeted = BudgetCalculator.largestUnbudgeted(budgets: settings.categoryBudgets, spending: byCategory)
        overAgain = BudgetCalculator.overAgain(budgets, lastMonth: SpendingInsights.byCategory(previousTransactions))
        averagePerDayMinor = hasTransactions
            ? SpendingInsights.averagePerDayMinor(totalMinor: totalMinor, month: month, now: now(), calendar: calendar) : nil

        var firstTrendMonth = month
        for _ in 1..<Self.trendMonths { firstTrendMonth = SpendingInsights.previousMonth(before: firstTrendMonth, calendar: calendar) }
        trend = SpendingInsights.monthly(repository.transactions(from: firstTrendMonth.start, to: month.end),
                                         count: Self.trendMonths, endingWith: month, calendar: calendar)
        trendAverageMinor = SpendingInsights.averageMinor(trend, excluding: isCurrentMonth ? month.start : nil)

        if let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now()),
           let weeksStart = calendar.date(byAdding: .day, value: -7 * Self.weekdayWeeks, to: thisWeek.start) {
            weekdayAverages = SpendingInsights.weekdayAverages(repository.transactions(from: weeksStart, to: thisWeek.start),
                                                               weeks: Self.weekdayWeeks, before: thisWeek.start,
                                                               since: repository.earliestTransactionDate(), calendar: calendar)
        } else {
            weekdayAverages = []
        }

        // Long enough to see a yearly payment twice.
        let historyStart = calendar.date(byAdding: .day, value: -400, to: now()) ?? now()
        let found = RecurringPaymentDetector.detect(in: repository.transactions(from: historyStart, to: now().addingTimeInterval(86_400)),
                                                    now: now(), calendar: calendar)
        recurring = found.filter { !settings.hiddenRegularPayments.contains($0.id) }
        hiddenRecurring = found.filter { settings.hiddenRegularPayments.contains($0.id) }
        outsideRegularMinor = recurring.isEmpty ? nil : SpendingInsights.outsideRegularMinor(transactions, regular: recurring)

        let renewalStart = calendar.date(byAdding: .day, value: -Self.yearlyRenewalHistoryDays, to: now()) ?? now()
        let yearly = RecurringPaymentDetector.detect(in: repository.transactions(from: renewalStart, to: now().addingTimeInterval(86_400)),
                                                     now: now(), calendar: calendar)
            .filter { !settings.hiddenRegularPayments.contains($0.id) }
        yearlyRenewalsSoon = RecurringPaymentDetector.yearlyRenewals(yearly, now: now(), calendar: calendar)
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
