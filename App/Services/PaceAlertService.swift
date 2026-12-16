import Foundation
import SharedModels

/// Settings → Notifications → Spending pace alert. Once a month, between the 10th and the 25th,
/// after a bank update: if the budgeted categories are on track to end the month over their
/// budgets together (the "At this pace" figure on Insights' Budgets page, with rollover), one
/// notification says by about how much. Tapping it opens Budgets. Off until switched on; worked out
/// on this iPhone, nothing is sent anywhere, and never for sample data.
@MainActor
final class PaceAlertService {
    /// Starts with the budget alerts' prefix, so `NotificationRouter` opens Budgets for it (the rest,
    /// "pace.2026-12", isn't a category record, so no single budget is picked) and it carries the
    /// "View budget" button.
    nonisolated static let notificationPrefix = NotificationRoute.budgetPrefix + "pace."

    /// The running app's instance (set by `start(in:)`), for the switch in Settings.
    static var current: PaceAlertService?

    let settings: PaceAlertSettings
    private let appSettings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    private let now: () -> Date
    /// Sample data (and UI tests) never send it.
    private let isSampleData: Bool

    init(appSettings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, defaults: UserDefaults,
         isSampleData: Bool, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        settings = PaceAlertSettings(defaults: defaults)
        self.appSettings = appSettings
        self.repository = repository
        self.scheduler = scheduler
        self.calendar = calendar
        self.now = now
        self.isSampleData = isSampleData
    }

    /// Creates the running app's instance and has it look again after every bank sync (keeping
    /// whatever else listens to the sync). Sample data and UI tests get the switch but no hook.
    static func start(in environment: AppEnvironment) {
        let service = PaceAlertService(appSettings: environment.settings, repository: environment.transactionRepository,
                                       scheduler: environment.notificationScheduler, defaults: environment.defaults,
                                       isSampleData: environment.isUITesting)
        current = service
        guard !environment.isUITesting else { return }
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [service] in
            synced?()
            Task { await service.check() }
        }
    }

    nonisolated static func notificationID(month: String) -> String { notificationPrefix + month }

    /// Turns the alert on (asking for permission first) or off. Returns whether it's on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled, !(await scheduler.requestAuthorization()) {
            settings.isEnabled = false
            return false
        }
        settings.isEnabled = enabled
        if enabled { await check() }
        return enabled
    }

    /// Sends this month's alert if the pace calls for it and it hasn't been sent yet.
    func check() async {
        guard settings.isEnabled, !isSampleData else { return }
        let budgets = appSettings.categoryBudgets
        guard !budgets.isEmpty else { return }
        let now = now()
        guard PaceAlertPlan.isInWindow(now, calendar: calendar),
              settings.sentMonth != BudgetAlertPlanner.monthKey(for: now, calendar: calendar) else { return }
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        let spending = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
        let rollover = BudgetRollover.carries(budgets: budgets, into: month, calendar: calendar) { repository.transactions(from: $0, to: $1) }
        let statuses = BudgetCalculator.statuses(budgets: budgets, spending: spending, rollover: rollover)
        guard let plan = PaceAlertPlan.make(statuses: statuses, now: now, sentMonth: settings.sentMonth, calendar: calendar) else { return }
        // Recorded first: a second sync finishing meanwhile mustn't send it twice.
        settings.sentMonth = plan.month
        await scheduler.deliver(id: Self.notificationID(month: plan.month), title: plan.title, body: plan.body)
    }
}

/// Whether this month's pace alert is due, and what it says. Pure, for the tests.
struct PaceAlertPlan: Equatable {
    /// The days of the month it can come on. Before the 10th a projection swings too much; after
    /// the 25th there's little left to change.
    static let days = 10...25
    /// Under £1 over isn't worth a notification (the Budgets page doesn't mention it either).
    static let minimumOverMinor = 100

    /// "2026-12".
    let month: String
    /// About how much the budgeted categories end the month over their budgets.
    let overMinor: Int

    static func isInWindow(_ now: Date, calendar: Calendar = .current) -> Bool {
        days.contains(calendar.component(.day, from: now))
    }

    /// Nil when it isn't due: outside the 10th to the 25th, already sent this month, no budgets, or
    /// the budgeted categories aren't on track to end at least £1 over their budgets together.
    static func make(statuses: [BudgetStatus], now: Date, sentMonth: String?, calendar: Calendar = .current) -> PaceAlertPlan? {
        guard isInWindow(now, calendar: calendar) else { return nil }
        let month = BudgetAlertPlanner.monthKey(for: now, calendar: calendar)
        guard sentMonth != month else { return nil }
        let interval = SpendingInsights.month(containing: now, calendar: calendar)
        guard let over = BudgetCalculator.projectedAgainstBudgetsMinor(statuses, month: interval, now: now),
              over >= minimumOverMinor else { return nil }
        return PaceAlertPlan(month: month, overMinor: over)
    }

    var title: String { String(localized: "Spending is ahead of your budgets") }

    var body: String {
        String(localized: "At this pace, budgeted categories end the month about \(MoneyFormatting.string(minorUnits: overMinor)) over their budgets.")
    }
}

/// The pace alert's own settings, in the app's defaults (so "Delete all my data" removes them).
/// Nothing is cached, so every reader sees the latest values.
struct PaceAlertSettings {
    let defaults: UserDefaults

    enum Keys {
        static let enabled = "paceAlert.enabled"
        static let sentMonth = "paceAlert.sentMonth"
    }

    /// Off at first.
    var isEnabled: Bool {
        get { defaults.bool(forKey: Keys.enabled) }
        nonmutating set { defaults.set(newValue, forKey: Keys.enabled) }
    }

    /// The month ("2026-12") the alert was last sent for.
    var sentMonth: String? {
        get { defaults.string(forKey: Keys.sentMonth) }
        nonmutating set { defaults.set(newValue, forKey: Keys.sentMonth) }
    }
}
