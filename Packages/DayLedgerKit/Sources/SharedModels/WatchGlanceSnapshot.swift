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
                  hasBankConnection: snapshot.hasBankConnection)
    }
}
