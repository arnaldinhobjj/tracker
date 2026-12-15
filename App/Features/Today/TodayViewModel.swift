import BankKit
import Foundation
import Observation
import SharedModels

@MainActor
@Observable
final class TodayViewModel {
    private(set) var transactions: [BankTransaction] = []
    private(set) var totalSpentMinor = 0
    /// The part of today's total that's still pending (the amount can still change).
    private(set) var pendingSpentMinor = 0
    /// Average day over the last 30 days DayLedger has.
    private(set) var typicalDayMinor: Int?
    /// The same day last week, up to this time of day.
    private(set) var sameTimeLastWeekMinor: Int?

    /// This week so far (today included); nil on the week's first day, when it's just today.
    private(set) var weekSoFarMinor: Int?

    /// Yesterday's spending; nil when DayLedger's history starts after yesterday began.
    private(set) var yesterdayMinor: Int?

    static let typicalDayDays = 30
    private(set) var isRefreshing = false
    private(set) var lastUpdated: Date?
    private(set) var hasConnection = false
    /// Regular payments expected in the next week.
    private(set) var upcoming: [RecurringPayment] = []
    /// This month's budgets together (nil without any).
    private(set) var budgetSummary: BudgetSummary?
    /// What's left across all budgets per day for the rest of the month (nil with nothing left).
    private(set) var budgetPerDayMinor: Int?
    /// Today against the daily allowance from the budgets, for the card at the top (nil without any budget).
    private(set) var dailyAllowance: DailyAllowance?
    /// The under-budget streak and its badges, for the streak card (nil without any budget or transaction).
    private(set) var streak: StreakMilestones?
    var error: UserFacingError?
    /// Why the last bank update failed, for the banner on Today (nil once one works).
    private(set) var syncProblem: SyncProblem?
    /// When the bank last updated without a problem: "Updated 5 min ago" under the hero card.
    private(set) var lastBankUpdate: Date?
    /// Sample data makes up its own bank, so Today says nothing about its updates.
    let showsSyncStatus: Bool
    /// A failure a UI test asked for, in place of the mock bank's update (see `SyncStatusUITest`).
    @ObservationIgnored private var simulatedFailure: BankError?

    private let repository: TransactionRepository
    private let bank: BankService
    private let sync: TransactionSyncService
    private let calendar: Calendar
    private let now: () -> Date
    private let metrics: MetricsReporter
    /// What the last full reload was worked out from: `onAppear` skips the reload when nothing
    /// has changed since (the launch calls it twice, and so does every return to the app).
    @ObservationIgnored private var lastReload: ReloadKey?

    /// Don't hit the bank more often than this when the screen reappears.
    static let staleAfter: TimeInterval = 5 * 60

    /// Regular payments the user hid (not shown as coming up).
    private let hiddenRegularPayments: () -> Set<String>
    private let budgets: () -> [SpendCategory: Int]

    init(repository: TransactionRepository, bank: BankService, sync: TransactionSyncService,
         hiddenRegularPayments: @escaping () -> Set<String> = { [] },
         budgets: @escaping () -> [SpendCategory: Int] = { [:] },
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init, metrics: MetricsReporter = .shared,
         isSampleData: Bool = SampleDataMode.isActive(), simulatedFailure: BankError? = SyncStatusUITest.simulatedFailure()) {
        showsSyncStatus = !isSampleData
        self.simulatedFailure = simulatedFailure
        self.hiddenRegularPayments = hiddenRegularPayments
        self.budgets = budgets
        self.repository = repository
        self.bank = bank
        self.sync = sync
        self.calendar = calendar
        self.now = now
        self.metrics = metrics
        // The screen's very first frame already shows today's cached payments and total, not an
        // empty day or "Connect your bank" until the first reload. Only today's rows: cheap.
        showCachedToday()
    }

    /// Shows cached data immediately (before any sync), then refreshes if it is stale.
    func onAppear() async {
        reloadFromCacheIfChanged()
        // Today is showing the cached transactions: that's the end of a launch.
        metrics.endLaunch()
        let isStale = lastUpdated.map { now().timeIntervalSince($0) > Self.staleAfter } ?? true
        if hasConnection && isStale {
            await refresh()
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let outcome = await syncOrSimulatedFailure()
        syncProblem = SyncProblem.make(failures: outcome.failures, storageError: outcome.storageError, now: now(), calendar: calendar)
        if let failure = outcome.failures.first {
            error = UserFacingError(failure.error)
        } else if let storageError = outcome.storageError {
            error = UserFacingError(title: String(localized: "Couldn't save transactions"), message: storageError.localizedDescription, action: .retry)
        } else {
            error = nil
        }
        reloadFromCache()
    }

    /// The banner's "Try again". A simulated offline failure (UI tests) clears; access that ended doesn't.
    func retry() async {
        if case .network = simulatedFailure { simulatedFailure = nil }
        await refresh()
    }

    private func syncOrSimulatedFailure() async -> TransactionSyncService.Outcome {
        guard let simulatedFailure, let connection = bank.connections().first else { return await sync.sync(now: now()) }
        return TransactionSyncService.Outcome(failures: [BankConnectionFailure(connection: connection, error: simulatedFailure)])
    }

    /// Today's payments, total and connection from the cache: the part of `reloadFromCache` the
    /// top of the screen needs.
    private func showCachedToday() {
        hasConnection = !bank.connections().isEmpty
        let today = SpendingCalculator.transactions(repository.transactions(on: now(), calendar: calendar), on: now(), calendar: calendar)
        transactions = today
        totalSpentMinor = SpendingCalculator.netSpendMinor(today)
        pendingSpentMinor = min(SpendingCalculator.pendingSpendMinor(today), max(0, totalSpentMinor))
        lastUpdated = sync.lastSuccessfulSync ?? repository.latestUpdate()
        lastBankUpdate = hasConnection ? sync.lastSuccessfulSync : nil
    }

    /// `reloadFromCache`, unless nothing it reads has changed since the last one (same data, the
    /// same minute, budgets, hidden payments and categories, and the same bank connections).
    func reloadFromCacheIfChanged() {
        guard currentReloadKey() != lastReload else { return }
        reloadFromCache()
    }

    func reloadFromCache() {
        lastReload = currentReloadKey()
        showCachedToday()
        upcoming = upcomingPayments()
        let current = now()
        let earliest = repository.earliestTransactionDate()
        if let start = calendar.date(byAdding: .day, value: -Self.typicalDayDays, to: calendar.startOfDay(for: current)) {
            let recent = repository.transactions(from: start, to: calendar.startOfDay(for: current))
            typicalDayMinor = SpendingInsights.averageDailySpendMinor(recent, days: Self.typicalDayDays, before: current,
                                                                      since: earliest, calendar: calendar)
        } else {
            typicalDayMinor = nil
        }
        if let lastWeek = calendar.date(byAdding: .day, value: -7, to: current) {
            sameTimeLastWeekMinor = SpendingInsights.sameTimeLastWeekMinor(repository.transactions(on: lastWeek, calendar: calendar),
                                                                            now: current, since: earliest, calendar: calendar)
        } else {
            sameTimeLastWeekMinor = nil
        }
        if let earliest, let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: current)),
           earliest <= yesterday {
            yesterdayMinor = SpendingCalculator.netSpendMinor(repository.transactions(on: yesterday, calendar: calendar),
                                                              on: yesterday, calendar: calendar)
        } else {
            yesterdayMinor = nil
        }
        if let week = calendar.dateInterval(of: .weekOfYear, for: current), week.start < calendar.startOfDay(for: current) {
            weekSoFarMinor = SpendingInsights.weekToDateMinor(repository.transactions(from: week.start, to: current.addingTimeInterval(1)),
                                                              now: current, calendar: calendar)
        } else {
            weekSoFarMinor = nil
        }
        reloadBudgets(now: current)
    }

    /// The month's budgets together, and today's share of what they leave.
    private func reloadBudgets(now current: Date) {
        let budgets = budgets().filter { $0.value > 0 }
        guard !budgets.isEmpty else {
            budgetSummary = nil
            budgetPerDayMinor = nil
            dailyAllowance = nil
            streak = nil
            return
        }
        let month = SpendingInsights.month(containing: current, calendar: calendar)
        let monthTransactions = repository.transactions(from: month.start, to: month.end)
        let rollover = BudgetRollover.carries(budgets: budgets, into: month, calendar: calendar) { repository.transactions(from: $0, to: $1) }
        budgetSummary = BudgetSummary(BudgetCalculator.statuses(budgets: budgets, spending: SpendingInsights.byCategory(monthTransactions), rollover: rollover))
        budgetPerDayMinor = budgetSummary.flatMap {
            BudgetCalculator.dailyAllowanceMinor(remainingMinor: $0.remainingMinor, month: month, now: current, calendar: calendar)
        }
        dailyAllowance = BudgetCalculator.dailyAllowance(budgets: budgets, transactions: monthTransactions, month: month,
                                                         now: current, calendar: calendar, rollover: rollover)
        streak = streakMilestones(budgets: budgets, now: current)
    }

    /// The same run the streak widget shows: from the same history, counted from the same day.
    private func streakMilestones(budgets: [SpendCategory: Int], now current: Date) -> StreakMilestones? {
        guard let earliest = repository.earliestTransactionDate() else { return nil }
        let start = WidgetSnapshot.Streak.historyStart(now: current, calendar: calendar)
        // Quiet days at the start of the window still count, back to the first transaction ever.
        return StreakMilestones.make(from: repository.transactions(from: start, to: current.addingTimeInterval(1)),
                                     budgets: budgets, now: current, countingFrom: max(start, earliest), calendar: calendar,
                                     rollover: BudgetRollover.enabledCategories)
    }

    /// Needs a year or so of history to spot yearly payments.
    static let recurringHistoryDays = 400

    private func upcomingPayments() -> [RecurringPayment] {
        let current = now()
        guard let start = calendar.date(byAdding: .day, value: -Self.recurringHistoryDays, to: calendar.startOfDay(for: current)) else {
            return []
        }
        let history = repository.transactions(from: start, to: current.addingTimeInterval(86_400))
        let hidden = hiddenRegularPayments()
        let recurring = RecurringPaymentDetector.detect(in: history, now: current, calendar: calendar).filter { !hidden.contains($0.id) }
        return RecurringPaymentDetector.upcoming(recurring, now: current, calendar: calendar)
    }

    /// How many purchases (payments counted in spending) there have been today.
    var purchaseCountToday: Int { transactions.filter(SpendingCalculator.isSpend).count }

    /// Today's largest single purchase, once there are at least two to pick from.
    var biggestPurchaseToday: BankTransaction? {
        guard transactions.filter(SpendingCalculator.isSpend).count >= 2 else { return nil }
        return SpendingInsights.biggestPurchases(transactions, limit: 1).first
    }

    /// How many different merchants were paid today.
    var merchantCountToday: Int { SpendingInsights.merchantCount(transactions) }

    /// Net spending per purchase today, once there are at least two.
    var averagePurchaseToday: Int? {
        guard purchaseCountToday >= 2 else { return nil }
        return SpendingInsights.averagePurchaseMinor(transactions)
    }

    /// Refunds that came in today.
    var refundsToday: Refunds { SpendingInsights.refunds(transactions) }

    /// Today's earliest purchase with a time.
    var firstPurchaseToday: BankTransaction? { SpendingInsights.firstPurchase(transactions) }

    /// Today's smallest purchase, among two or more, when it's less than the biggest.
    var smallestPurchaseToday: BankTransaction? { SpendingInsights.smallestPurchase(transactions) }

    /// Today's latest purchase with a time, once two or more have one.
    var lastPurchaseToday: BankTransaction? { SpendingInsights.lastPurchase(transactions) }

    /// The category most of today's spending went to, once there are at least two purchases.
    var topCategoryToday: CategorySpend? {
        guard purchaseCountToday >= 2 else { return nil }
        return SpendingInsights.byCategory(transactions).first
    }

    /// Everything `reloadFromCache` depends on, cheaply: a count and one row from the store.
    private struct ReloadKey: Equatable {
        var data: TransactionDataVersion
        var minute: Date
        var connections: Int
        var lastSync: Date?
        var budgets: [SpendCategory: Int]
        var hidden: Set<String>
        var customCategoryIDs: [String]
        /// The budgets that roll over: switching one changes the limits without changing `budgets`.
        var rollover = BudgetRollover.enabledCategories
    }

    private func currentReloadKey() -> ReloadKey {
        let current = now()
        return ReloadKey(
            data: TransactionDataVersion(count: repository.countOlder(than: .distantFuture), latestUpdate: repository.latestUpdate()),
            minute: calendar.dateInterval(of: .minute, for: current)?.start ?? current,
            connections: bank.connections().count,
            lastSync: sync.lastSuccessfulSync,
            budgets: budgets(),
            hidden: hiddenRegularPayments(),
            customCategoryIDs: CustomCategories.all.map(\.id)
        )
    }

    /// "Today", "Tomorrow" or the weekday.
    func dueText(for payment: RecurringPayment) -> String {
        if calendar.isDate(payment.nextExpected, inSameDayAs: now()) { return String(localized: "Today") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now()), calendar.isDate(payment.nextExpected, inSameDayAs: tomorrow) {
            return String(localized: "Tomorrow")
        }
        return payment.nextExpected.formatted(.dateTime.weekday(.wide))
    }
}
