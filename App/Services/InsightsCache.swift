import Foundation
import SharedModels

/// Identifies the cached transactions as they are now: it changes whenever a transaction is added,
/// removed or edited (every write stamps `updatedAt` with the time of the change).
struct TransactionDataVersion: Hashable, Sendable {
    var count: Int
    var latestUpdate: Date?
}

/// Everything an Insights result depends on. Two equal keys give the same numbers, so a result can
/// be shown again without working it out (going back to a month, or the tab reappearing with
/// nothing changed).
struct InsightsCacheKey: Hashable, Sendable {
    var monthStart: Date
    var data: TransactionDataVersion
    /// The time, to the hour: "so far this month", the projection and the 7-day comparison move on
    /// with the clock even when no transaction changes.
    var hour: Date
    var budgets: [SpendCategory: Int]
    var hiddenRegularPayments: Set<String>
    var largePaymentThresholdMinor: Int
    /// The user's own categories: a deleted one reads as Other without any transaction changing.
    var customCategoryIDs: [String]
    /// The budgets that roll over (turning one on changes this month's limit).
    var rolloverCategories = BudgetRollover.enabledCategories

    init(month: DateInterval, data: TransactionDataVersion, now: Date, calendar: Calendar, budgets: [SpendCategory: Int],
         hiddenRegularPayments: Set<String>, largePaymentThresholdMinor: Int, customCategoryIDs: [String]) {
        monthStart = month.start
        self.data = data
        hour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        self.budgets = budgets
        self.hiddenRegularPayments = hiddenRegularPayments
        self.largePaymentThresholdMinor = largePaymentThresholdMinor
        self.customCategoryIDs = customCategoryIDs
    }
}

/// Recent Insights results, newest last. Only results for the current transactions are kept: a
/// result for an older data version can never be asked for again, so storing a new version drops
/// the rest. Held in memory only.
@MainActor
final class InsightsCache {
    static let defaultCapacity = 6

    private let capacity: Int
    private var entries: [(key: InsightsCacheKey, snapshot: InsightsSnapshot)] = []

    init(capacity: Int = InsightsCache.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    var count: Int { entries.count }

    func snapshot(for key: InsightsCacheKey) -> InsightsSnapshot? {
        guard let index = entries.firstIndex(where: { $0.key == key }) else { return nil }
        // Most recently used last, so it's the last to go.
        let entry = entries.remove(at: index)
        entries.append(entry)
        return entry.snapshot
    }

    func store(_ snapshot: InsightsSnapshot, for key: InsightsCacheKey) {
        entries.removeAll { $0.key == key || $0.key.data != key.data }
        entries.append((key, snapshot))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    func removeAll() { entries.removeAll() }
}

/// The date ranges Insights reads for one month. Every range sits inside `window`, so the
/// transactions are fetched once (on the main actor, where the store lives) and the rest is
/// worked out from that list anywhere.
struct InsightsRanges: Sendable {
    let month: DateInterval
    let previousMonth: DateInterval
    let sameMonthLastYear: DateInterval?
    /// The 400 days before the month (are this month's merchants new?).
    let newMerchantHistory: DateInterval?
    let payday: DateInterval?
    let fortnight: DateInterval?
    let paydayHistory: DateInterval?
    let trend: DateInterval
    /// The full weeks before this one (weekday averages), and where this week starts.
    let weekdays: DateInterval?
    let recurring: DateInterval
    let yearlyRenewals: DateInterval

    init(month: DateInterval, now: Date, calendar: Calendar) {
        self.month = month
        previousMonth = SpendingInsights.previousMonth(before: month, calendar: calendar)
        sameMonthLastYear = calendar.date(byAdding: .year, value: -1, to: month.start).map {
            SpendingInsights.month(containing: $0, calendar: calendar)
        }
        newMerchantHistory = calendar.date(byAdding: .day, value: -InsightsSnapshot.newMerchantHistoryDays, to: month.start).map {
            DateInterval(start: $0, end: month.start)
        }
        let today = calendar.startOfDay(for: now)
        let throughNow = now.addingTimeInterval(1)
        payday = calendar.date(byAdding: .day, value: -SpendingInsights.paydayLookbackDays, to: today).map {
            DateInterval(start: min($0, throughNow), end: throughNow)
        }
        fortnight = calendar.date(byAdding: .day, value: -13, to: today).map { DateInterval(start: min($0, throughNow), end: throughNow) }
        paydayHistory = calendar.date(byAdding: .day, value: -InsightsSnapshot.paydayHistoryDays, to: today).map {
            DateInterval(start: min($0, throughNow), end: throughNow)
        }
        var firstTrendMonth = month
        for _ in 1..<InsightsSnapshot.trendMonths { firstTrendMonth = SpendingInsights.previousMonth(before: firstTrendMonth, calendar: calendar) }
        trend = DateInterval(start: firstTrendMonth.start, end: month.end)
        if let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
           let weeksStart = calendar.date(byAdding: .day, value: -7 * InsightsSnapshot.weekdayWeeks, to: thisWeek.start) {
            weekdays = DateInterval(start: weeksStart, end: thisWeek.start)
        } else {
            weekdays = nil
        }
        let tomorrowThisTime = now.addingTimeInterval(86_400)
        // Long enough to see a yearly payment twice.
        let recurringStart = calendar.date(byAdding: .day, value: -InsightsSnapshot.recurringHistoryDays, to: now) ?? now
        recurring = DateInterval(start: recurringStart, end: tomorrowThisTime)
        let renewalStart = calendar.date(byAdding: .day, value: -InsightsSnapshot.yearlyRenewalHistoryDays, to: now) ?? now
        yearlyRenewals = DateInterval(start: renewalStart, end: tomorrowThisTime)
    }

    /// The one span that covers every range above.
    var window: DateInterval {
        let all = [month, previousMonth, trend, recurring, yearlyRenewals]
            + [sameMonthLastYear, newMerchantHistory, payday, fortnight, paydayHistory, weekdays].compactMap { $0 }
        let start = all.map(\.start).min() ?? month.start
        let end = all.map(\.end).max() ?? month.end
        return DateInterval(start: start, end: max(start, end))
    }
}

/// What the Insights screen needs to work out a month, gathered on the main actor.
struct InsightsInput: Sendable {
    var ranges: InsightsRanges
    var now: Date
    var calendar: Calendar
    /// Every cached transaction in `ranges.window`, newest first (as the repository returns them).
    var transactions: [BankTransaction]
    /// When the oldest cached transaction happened.
    var earliest: Date?
    var budgets: [SpendCategory: Int]
    var hiddenRegularPayments: Set<String>
    var largePaymentThresholdMinor: Int
    /// The budgets that roll over, read with the rest of the settings (not again off the main
    /// thread, where a change since would be cached under the old key).
    var rolloverCategories = BudgetRollover.enabledCategories

    /// The same as `TransactionRepository.transactions(from:to:)` for a span inside the window:
    /// `start` inclusive, `end` exclusive, newest first.
    func transactions(from start: Date, to end: Date) -> [BankTransaction] {
        transactions.filter { $0.timestamp >= start && $0.timestamp < end }
    }

    func transactions(in interval: DateInterval) -> [BankTransaction] {
        transactions(from: interval.start, to: interval.end)
    }
}

/// One month of Insights, worked out from an `InsightsInput`. A pure value: it can be computed off
/// the main thread and kept in `InsightsCache`.
struct InsightsSnapshot: Sendable {
    static let trendMonths = 6
    static let weekdayWeeks = 8
    static let newMerchantHistoryDays = 400
    /// Long enough to see four monthly paydays.
    static let paydayHistoryDays = 130
    /// Long enough to see a yearly payment twice.
    static let recurringHistoryDays = 400
    /// A yearly payment due soon was last paid about a year ago and before that about two: the
    /// usual 400 days of history can't see both.
    static let yearlyRenewalHistoryDays = 760

    var totalMinor = 0
    var previousTotalMinor = 0
    var byCategory: [CategorySpend] = []
    var previousByCategory: [SpendCategory: Int] = [:]
    var daily: [DailySpend] = []
    var budgets: [BudgetStatus] = []
    var hasTransactions = false
    var recurring: [RecurringPayment] = []
    var hiddenRecurring: [RecurringPayment] = []
    var trend: [MonthlySpend] = []
    var trendAverageMinor: Int?
    var noSpendDays: NoSpendDays?
    var projectedTotalMinor: Int?
    var topMerchants: [MerchantSpend] = []
    var biggestPurchases: [BankTransaction] = []
    var moneyInAndOut = MoneyInAndOut(inMinor: 0, outMinor: 0)
    var weekdayAverages: [WeekdaySpend] = []
    var averagePerDayMinor: Int?
    var unbudgetedMinor = 0
    var sincePayday: PaydaySpend?
    var smallPurchases = SmallPurchases(count: 0, totalMinor: 0)
    var largePurchases = LargePurchases(count: 0, totalMinor: 0)
    var newMerchants: [MerchantSpend] = []
    var mostExpensiveDay: DailySpend?
    var merchantRises: [MerchantChange] = []
    var weekendSplit: WeekendSplit?
    var refunds = Refunds(count: 0, totalMinor: 0)
    var biggestRefund: BankTransaction?
    var sevenDays: SevenDays?
    var paymentStats: PaymentStats?
    var previousPaymentStats: PaymentStats?
    var sameMonthLastYearMinor: Int?
    var pendingMinor = 0
    var timeOfDay: [TimeOfDaySpend] = []
    var overAgain: [SpendCategory] = []
    var mostFrequentMerchant: MerchantSpend?
    var previousIncomeMinor = 0
    var purchaseCount = 0
    var previousPurchaseCount = 0
    var merchantCount = 0
    var previousMerchantCount = 0
    var spendingDays: (days: Int, of: Int)?
    var outsideRegularMinor: Int?
    var busiestDay: DayPurchases?
    var cash = CashWithdrawals(count: 0, totalMinor: 0)
    var longestNoSpendRun = 0
    var largestUnbudgeted: CategorySpend?
    var nextPayday: Date?
    var yearlyRenewalsSoon: [RecurringPayment] = []

    /// Nothing worked out yet (before the first load).
    static let empty = InsightsSnapshot()

    private init() {}

    init(computing input: InsightsInput) {
        let ranges = input.ranges
        let month = ranges.month
        let calendar = input.calendar
        let current = input.now
        let earliest = input.earliest
        let isCurrentMonth = month.contains(current) && current < month.end
        let today = calendar.startOfDay(for: current)

        let transactions = input.transactions(in: month)
        hasTransactions = !transactions.isEmpty
        totalMinor = SpendingCalculator.netSpendMinor(transactions)
        byCategory = SpendingInsights.byCategory(transactions)
        topMerchants = SpendingInsights.topMerchants(transactions)
        mostFrequentMerchant = SpendingInsights.mostFrequentMerchant(transactions)
        timeOfDay = SpendingInsights.byTimeOfDay(transactions, calendar: calendar)
        biggestPurchases = SpendingInsights.biggestPurchases(transactions)
        moneyInAndOut = SpendingInsights.moneyInAndOut(transactions)
        let daily = SpendingInsights.daily(transactions, in: month, now: current, calendar: calendar)
        self.daily = daily
        noSpendDays = earliest.flatMap {
            SpendingInsights.noSpendDays(daily, since: $0, before: isCurrentMonth ? current : nil, calendar: calendar)
        }
        longestNoSpendRun = earliest.map {
            SpendingInsights.longestNoSpendRun(daily, since: $0, before: isCurrentMonth ? current : nil, calendar: calendar)
        } ?? 0
        cash = SpendingInsights.cashWithdrawals(transactions)
        busiestDay = SpendingInsights.busiestDay(transactions, calendar: calendar)
        spendingDays = earliest.flatMap {
            SpendingInsights.spendingDays(daily, since: $0, through: isCurrentMonth ? current : nil, calendar: calendar)
        }

        let previous = ranges.previousMonth
        let previousTransactions = input.transactions(in: previous)
        let daysSoFar = (calendar.dateComponents([.day], from: month.start, to: today).day ?? 0) + 1
        let comparison = isCurrentMonth
            ? SpendingInsights.transactions(previousTransactions, firstDays: daysSoFar, of: previous, calendar: calendar)
            : previousTransactions
        previousTotalMinor = SpendingCalculator.netSpendMinor(comparison)
        pendingMinor = SpendingInsights.pendingSpendMinor(transactions)
        if let lastYear = ranges.sameMonthLastYear {
            sameMonthLastYearMinor = SpendingInsights.sameMonthLastYearMinor(
                input.transactions(in: lastYear), month: month, firstDays: isCurrentMonth ? daysSoFar : nil,
                earliest: earliest, calendar: calendar)
        }
        previousByCategory = Dictionary(SpendingInsights.byCategory(comparison).map { ($0.category, $0.amountMinor) },
                                        uniquingKeysWith: +)
        merchantRises = SpendingInsights.merchantRises(current: transactions, previous: comparison)
        smallPurchases = SpendingInsights.smallPurchases(transactions)
        largePurchases = SpendingInsights.largePurchases(transactions, atLeast: input.largePaymentThresholdMinor)
        mostExpensiveDay = SpendingInsights.mostExpensiveDay(daily)
        let finishedDays = isCurrentMonth ? daily.filter { $0.day < today } : daily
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
        if let history = ranges.newMerchantHistory {
            newMerchants = SpendingInsights.newMerchants(transactions, earlier: input.transactions(in: history),
                                                         hasEarlierHistory: earliest.map { $0 < month.start } ?? false)
        }
        if let range = ranges.payday {
            sincePayday = SpendingInsights.sincePayday(input.transactions(in: range), now: current, calendar: calendar)
        }
        if let range = ranges.fortnight {
            sevenDays = SpendingInsights.sevenDays(input.transactions(in: range), now: current, firstDay: earliest, calendar: calendar)
        }
        if let range = ranges.paydayHistory {
            nextPayday = SpendingInsights.nextPayday(input.transactions(in: range), now: current, calendar: calendar)
        }

        projectedTotalMinor = isCurrentMonth
            ? SpendingInsights.projectedMonthEndMinor(spentMinor: totalMinor, month: month, now: current) : nil

        // A past month is judged against the amounts set then (BudgetHistory), when they were kept.
        let monthBudgets = isCurrentMonth ? input.budgets : (BudgetHistory.setAmounts(for: month.start, calendar: calendar) ?? input.budgets)
        budgets = BudgetCalculator.statuses(budgets: monthBudgets, spending: byCategory,
                                            rollover: BudgetRollover.carries(budgets: BudgetRollover.lastMonthAmounts(monthBudgets, before: month, calendar: calendar),
                                                                             enabled: input.rolloverCategories, lastMonth: previousTransactions))
        unbudgetedMinor = BudgetCalculator.unbudgetedSpendMinor(budgets: monthBudgets, spending: byCategory)
        largestUnbudgeted = BudgetCalculator.largestUnbudgeted(budgets: monthBudgets, spending: byCategory)
        overAgain = BudgetCalculator.overAgain(budgets, lastMonth: SpendingInsights.byCategory(previousTransactions))
        averagePerDayMinor = hasTransactions
            ? SpendingInsights.averagePerDayMinor(totalMinor: totalMinor, month: month, now: current, calendar: calendar) : nil

        trend = SpendingInsights.monthly(input.transactions(in: ranges.trend), count: Self.trendMonths, endingWith: month, calendar: calendar)
        trendAverageMinor = SpendingInsights.averageMinor(trend, excluding: isCurrentMonth ? month.start : nil)

        if let weeks = ranges.weekdays {
            weekdayAverages = SpendingInsights.weekdayAverages(input.transactions(in: weeks), weeks: Self.weekdayWeeks, before: weeks.end,
                                                               since: earliest, calendar: calendar)
        }

        let hidden = input.hiddenRegularPayments
        let found = RecurringPaymentDetector.detect(in: input.transactions(in: ranges.recurring), now: current, calendar: calendar)
        recurring = found.filter { !hidden.contains($0.id) }
        hiddenRecurring = found.filter { hidden.contains($0.id) }
        outsideRegularMinor = recurring.isEmpty ? nil : SpendingInsights.outsideRegularMinor(transactions, regular: recurring)

        let yearly = RecurringPaymentDetector.detect(in: input.transactions(in: ranges.yearlyRenewals), now: current, calendar: calendar)
            .filter { !hidden.contains($0.id) }
        yearlyRenewalsSoon = RecurringPaymentDetector.yearlyRenewals(yearly, now: current, calendar: calendar)
    }
}
