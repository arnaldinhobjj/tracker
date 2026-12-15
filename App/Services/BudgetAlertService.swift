import Foundation
import SharedModels

/// Settings → Notifications → Budget alerts: a notification when a category reaches 80% of its
/// monthly budget, and another if it goes over. Worked out on this iPhone after each bank update;
/// nothing is sent anywhere.
@MainActor
final class BudgetAlertService {
    private let settings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar

    init(settings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, calendar: Calendar = .current) {
        self.settings = settings
        self.repository = repository
        self.scheduler = scheduler
        self.calendar = calendar
    }

    /// Turns alerts on (asking for permission first) or off. Returns whether they are on.
    @discardableResult
    func setEnabled(_ enabled: Bool, now: Date = Date()) async -> Bool {
        if enabled, !(await scheduler.requestAuthorization()) {
            settings.budgetAlertsEnabled = false
            return false
        }
        settings.budgetAlertsEnabled = enabled
        if enabled { await check(now: now) }
        return enabled
    }

    /// Sends the alerts this month's spending calls for that haven't been sent yet.
    func check(now: Date = Date()) async {
        guard settings.budgetAlertsEnabled, !settings.categoryBudgets.isEmpty else { return }
        let month = SpendingInsights.month(containing: now, calendar: calendar)
        let monthKey = BudgetAlertPlanner.monthKey(for: now, calendar: calendar)
        let spending = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
        let rollover = BudgetRollover.carries(budgets: settings.categoryBudgets, into: month, calendar: calendar) { repository.transactions(from: $0, to: $1) }
        let statuses = BudgetCalculator.statuses(budgets: settings.categoryBudgets, spending: spending, rollover: rollover)
        // Only this month's records are needed.
        var sent = settings.budgetAlertsSent.filter { $0.hasPrefix(monthKey + "|") }
        for alert in BudgetAlertPlanner.due(statuses: statuses, alreadySent: sent, month: monthKey) {
            let key = BudgetAlertPlanner.key(alert.status.category, alert.level, month: monthKey)
            let (title, body) = Self.text(for: alert)
            await scheduler.deliver(id: NotificationRoute.budgetPrefix + key, title: title, body: body)
            sent.insert(key)
        }
        if sent != settings.budgetAlertsSent { settings.budgetAlertsSent = sent }
    }

    static func text(for alert: BudgetAlert) -> (title: String, body: String) {
        let name = alert.status.category.displayName
        let spent = MoneyFormatting.string(minorUnits: alert.status.spentMinor)
        let limit = MoneyFormatting.string(minorUnits: alert.status.limitMinor)
        switch alert.level {
        case .over:
            return (String(localized: "Over your \(name) budget"),
                    String(localized: "You've spent \(spent) on \(name.lowercased()) this month, over your \(limit) budget."))
        default:
            let left = MoneyFormatting.string(minorUnits: max(0, alert.status.remainingMinor))
            return (String(localized: "Nearly at your \(name) budget"),
                    String(localized: "\(spent) of \(limit) spent this month. \(left) left."))
        }
    }
}
