import Foundation

extension WatchGlance {
    /// The watch's figures from the widget snapshot, as the widgets would show them at `now`.
    /// Kept apart from WatchGlance.swift, which the watch compiles on its own without the snapshot.
    public init(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) {
        let shown = snapshot.displayed(at: now, calendar: calendar)
        let streak = snapshot.displayedStreak(at: now, calendar: calendar)
        self.init(day: shown.day, generatedAt: snapshot.generatedAt, currency: shown.currency,
                  spentTodayMinor: shown.totalSpentMinor, transactionCount: shown.transactionCount,
                  leftTodayMinor: streak?.todayLeftMinor,
                  streak: streak.map { Streak(currentDays: $0.currentDays, isTodaySafe: $0.isTodaySafe) },
                  hasBankConnection: snapshot.hasBankConnection,
                  overTodayMinor: streak?.todayOverMinor.flatMap { $0 > 0 ? $0 : nil })
    }
}

extension WatchGlance {
    /// The glance with the second page's figures: this month's budgets that most need a look and
    /// the latest payments. `recent` should be the latest transactions, newest first; merchants
    /// go through `displayName` (renames), or are left out when `hidesMerchants` (Require Face ID).
    public func withDetails(budgets statuses: [BudgetStatus], month: Date?, recent: [BankTransaction],
                            hidesMerchants: Bool, displayName: (String) -> String = { $0 }) -> WatchGlance {
        var glance = self
        let sorted = statuses
            .filter { $0.limitMinor > 0 }
            .sorted { lhs, rhs in
                let left = Double(lhs.spentMinor) / Double(lhs.limitMinor)
                let right = Double(rhs.spentMinor) / Double(rhs.limitMinor)
                return left != right ? left > right : lhs.category.displayName < rhs.category.displayName
            }
        let budgets = sorted.prefix(Self.maxBudgets).map {
            Budget(id: $0.category.rawValue, name: $0.category.displayName, symbolName: $0.category.symbolName,
                   spentMinor: $0.spentMinor, limitMinor: $0.limitMinor)
        }
        glance.budgets = budgets.isEmpty ? nil : budgets
        glance.budgetsMonth = budgets.isEmpty ? nil : month
        glance.recent = recent
            .filter { $0.category != .transfer }
            .sorted { $0.timestamp > $1.timestamp }
            .prefix(Self.maxPayments)
            .map { Payment(id: $0.id, merchant: hidesMerchants ? nil : displayName($0.merchant), amountMinor: $0.amountMinor,
                           isCredit: $0.direction == .credit, date: $0.timestamp) }
        return glance
    }
}
