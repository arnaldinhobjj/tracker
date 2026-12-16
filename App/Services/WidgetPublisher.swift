import BankKit
import Foundation
import SharedModels
import WidgetKit

/// Writes the widget snapshot to the App Group and asks WidgetKit to reload,
/// but only when the content actually changed (reloads are budgeted by iOS). Also sends the
/// Apple Watch its glance, worked out from the same snapshot. The savings goal widgets get their
/// own snapshot file next to it (`GoalWidgetStore`), once `attachGoals` says where goals are.
@MainActor
final class WidgetPublisher {
    private let store: WidgetSnapshotStore?
    /// Nil whenever `store` is: sample data and the developer account never reach the goal widgets.
    private let goalStore: GoalWidgetStore?
    /// Money added with the goal widget's button that the app hasn't added yet. Nil with `goalStore`.
    let goalDeposits: GoalWidgetDepositStore?
    /// The balances widget's file (written by `AccountBalanceService` while the user has it on).
    let balancesStore: BalancesWidgetStore?
    /// Nil until `attachGoals`: until then the goal widgets' file is left alone.
    private var goals: (() -> [SavingsGoal])?
    private var completedGoals: () -> CompletedGoals = { CompletedGoals() }
    private let reloadGoals: () -> Void
    private let repository: TransactionRepository
    private let bank: BankService
    private let budgets: () -> [SpendCategory: Int]
    private let hiddenRegularPayments: () -> Set<String>
    private let reload: () -> Void
    private let sendToWatch: (WatchGlance?) -> Void

    init(store: WidgetSnapshotStore?, repository: TransactionRepository, bank: BankService,
         budgets: @escaping () -> [SpendCategory: Int] = { [:] },
         hiddenRegularPayments: @escaping () -> Set<String> = { [] },
         reload: @escaping () -> Void = {
             WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
             WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.streakWidgetKind)
             WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.categoryWidgetKind)
             WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.nextBillWidgetKind)
         },
         sendToWatch: @escaping (WatchGlance?) -> Void = { WatchSender.shared.send($0) },
         reloadGoals: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: GoalWidgetStore.widgetKind) }) {
        self.store = store
        goalStore = store.map { GoalWidgetStore(next: $0) }
        goalDeposits = goalStore.map { GoalWidgetDepositStore(next: $0) }
        balancesStore = store.map { BalancesWidgetStore(next: $0) }
        self.reloadGoals = reloadGoals
        self.repository = repository
        self.bank = bank
        self.budgets = budgets
        self.hiddenRegularPayments = hiddenRegularPayments
        self.reload = reload
        self.sendToWatch = sendToWatch
    }

    /// Today's spending as the widget (and Siri, and the daily summary) show it.
    func snapshot(now: Date = Date()) -> WidgetSnapshot {
        let connections = bank.connections()
        let recurring = regularPayments(now: now)
        return WidgetSnapshot.make(
            from: repository.transactions(on: now),
            now: now,
            hasBankConnection: !connections.isEmpty,
            needsReconnect: connections.contains { $0.needsReconnect },
            budgets: budgetSnapshot(now: now),
            upcoming: upcomingPayments(recurring, now: now),
            monthTotal: monthTotal(now: now, recurring: recurring),
            recentDays: recentDays(now: now),
            streak: streak(now: now)
        )
    }

    /// The under-budget streak, for the streak widget. Nil without budgets.
    private func streak(now: Date) -> WidgetSnapshot.Streak? {
        let limits = budgets()
        guard !limits.isEmpty else { return nil }
        guard let earliest = repository.earliestTransactionDate() else { return nil }
        let start = WidgetSnapshot.Streak.historyStart(now: now)
        // Quiet days at the start of the window still count, back to the first transaction ever.
        return WidgetSnapshot.Streak.make(from: repository.transactions(from: start, to: now.addingTimeInterval(1)),
                                          budgets: limits, now: now, countingFrom: max(start, earliest),
                                          rollover: BudgetRollover.enabledCategories)
    }

    /// Yesterday and a typical day, for Siri's "spent yesterday" and the daily summary.
    private func recentDays(now: Date) -> WidgetSnapshot.RecentDays {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let earliest = repository.earliestTransactionDate()
        var yesterdayMinor: Int?
        if let earliest, let yesterday = calendar.date(byAdding: .day, value: -1, to: today), earliest <= yesterday {
            yesterdayMinor = SpendingCalculator.netSpendMinor(repository.transactions(from: yesterday, to: today))
        }
        var typical: Int?
        if let start = calendar.date(byAdding: .day, value: -TodayViewModel.typicalDayDays, to: today) {
            typical = SpendingInsights.averageDailySpendMinor(repository.transactions(from: start, to: today),
                                                              days: TodayViewModel.typicalDayDays, before: now,
                                                              since: earliest, calendar: calendar)
        }
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let thisWeek = SpendingInsights.weekToDateMinor(repository.transactions(from: weekStart, to: now.addingTimeInterval(1)),
                                                        now: now, calendar: calendar)
        let todays = SpendingCalculator.transactions(repository.transactions(on: now), on: now, calendar: calendar)
        let biggest = SpendingInsights.biggestPurchases(todays, limit: 1).first
        return WidgetSnapshot.RecentDays(day: today, yesterdayMinor: yesterdayMinor, typicalDayMinor: typical, thisWeekMinor: thisWeek,
                                         biggestTodayMerchant: biggest.map { MerchantRenames.shown($0.merchant) }, biggestTodayMinor: biggest?.amountMinor)
    }

    /// This month's spending so far, for Siri's "spent this month".
    private func monthTotal(now: Date, recurring: [RecurringPayment]) -> WidgetSnapshot.MonthTotal {
        let month = SpendingInsights.month(containing: now)
        let transactions = repository.transactions(from: month.start, to: month.end)
        let top = SpendingInsights.byCategory(transactions).first
        let biggest = SpendingInsights.biggestPurchases(transactions, limit: 1).first
        return WidgetSnapshot.MonthTotal(month: month.start, spentMinor: SpendingCalculator.netSpendMinor(transactions),
                                         topCategory: top?.category.rawValue, topCategoryMinor: top?.amountMinor,
                                         byCategory: SpendingInsights.byCategoryRaw(transactions),
                                         biggestPurchaseMerchant: biggest.map { MerchantRenames.shown($0.merchant) }, biggestPurchaseMinor: biggest?.amountMinor,
                                         biggestPurchaseDate: biggest?.timestamp,
                                         regularPaymentsMonthlyMinor: RecurringPaymentDetector.monthlyTotalMinor(recurring),
                                         regularPaymentsCount: recurring.count)
    }

    /// Regular payments expected in the next week, for Siri's "what's coming up".
    /// The regular payments found in history, leaving out the ones the user hid.
    private func regularPayments(now: Date) -> [RecurringPayment] {
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -TodayViewModel.recurringHistoryDays, to: calendar.startOfDay(for: now)) else {
            return []
        }
        let hidden = hiddenRegularPayments()
        return RecurringPaymentDetector.detect(in: repository.transactions(from: start, to: now.addingTimeInterval(86_400)),
                                               now: now, calendar: calendar)
            .filter { !hidden.contains($0.id) }
    }

    private func upcomingPayments(_ recurring: [RecurringPayment], now: Date) -> [WidgetSnapshot.UpcomingPayment] {
        RecurringPaymentDetector.upcoming(recurring, now: now, calendar: Calendar.current).map {
            WidgetSnapshot.UpcomingPayment(merchant: MerchantRenames.shown($0.merchant), amountMinor: $0.amountMinor, date: $0.nextExpected)
        }
    }

    /// This month's budgets and spending against them, for Siri's "budget left".
    private func budgetSnapshot(now: Date) -> WidgetSnapshot.Budgets? {
        let limits = budgets()
        guard !limits.isEmpty else { return nil }
        let month = SpendingInsights.month(containing: now)
        let spending = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
        let rollover = BudgetRollover.carries(budgets: limits, into: month) { repository.transactions(from: $0, to: $1) }
        return WidgetSnapshot.Budgets(month: month.start, statuses: BudgetCalculator.statuses(budgets: limits, spending: spending, rollover: rollover))
    }

    /// Where the goal widgets read goals from (the cloud-synced goal repository) and which are done.
    func attachGoals(_ repository: GoalRepository, defaults: UserDefaults) {
        goals = { repository.goals() }
        completedGoals = { CompletedGoals(defaults: defaults) }
    }

    /// Writes the goals for the goal widgets and reloads them, only when something they show changed.
    /// Called after every goal change in the app, and by `publish`.
    @discardableResult
    func publishGoals(now: Date = Date()) -> Bool {
        guard let goalStore, let goals else { return false }
        // With the widget's taps the app hasn't added yet, so the widget never goes backwards.
        let snapshot = GoalWidgetSnapshot(goals(), completed: completedGoals(), generatedAt: now)
            .applying(goalDeposits?.load() ?? [])
        guard goalStore.saveIfChanged(snapshot) else { return false }
        reloadGoals()
        return true
    }

    @discardableResult
    func publish(now: Date = Date()) -> Bool {
        // No store (sample data, UI tests, the developer account): the watch hears nothing either.
        guard let store else { return false }
        // Goals sync from the account too, so they are checked every time.
        publishGoals(now: now)
        let snapshot = snapshot(now: now)
        // Every time, not only when the widgets change: the sender skips what the watch already has,
        // and this way a newly installed watch app gets today's figures on the next refresh.
        sendToWatch(WatchSender.glance(snapshot: snapshot, now: now, repository: repository))
        let previous = store.load()
        if let previous, previous.hasSameContent(as: snapshot) {
            return false
        }
        do {
            try store.save(snapshot)
            // Only what Siri and the daily summary read changed: the widgets needn't reload.
            if let previous, previous.widgetLooksTheSame(as: snapshot) { return false }
            reload()
            return true
        } catch {
            return false
        }
    }

    func clear() {
        store?.delete()
        reload()
        if let goalStore {
            goalStore.delete()
            goalDeposits?.remove(ids: Set(goalDeposits?.load().map(\.id) ?? []))
            reloadGoals()
        }
        if balancesStore?.delete() == true {
            WidgetCenter.shared.reloadTimelines(ofKind: BalancesWidgetStore.widgetKind)
        }
        if store != nil { sendToWatch(nil) }
    }
}
