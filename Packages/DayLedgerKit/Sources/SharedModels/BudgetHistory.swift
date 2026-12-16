import Foundation

/// Each month's budget amounts as the user set them, so a past month is judged against what its
/// budgets were then, not today's. Rollover uses it too: last month's leftover is last month's set
/// amount minus what was spent.
///
/// Kept in the app's defaults (cleared by "Delete all my data") as "yyyy-MM" → category raw value →
/// minor units, for the last `keptMonths` months. The current month's amounts are written whenever
/// rollover is worked out for it (`BudgetRollover.carries(budgets:into:)`), which happens at launch,
/// at the start of a month and after every budget change. Months before this was kept have no
/// entry, and callers fall back to today's amounts.
public enum BudgetHistory {
    public static let storageKey = "budgets.history"
    public static let keptMonths = 24

    /// The amounts set for the month containing `month`, or nil when they weren't recorded.
    public static func setAmounts(for month: Date, calendar: Calendar = .current) -> [SpendCategory: Int]? {
        guard let defaults = BudgetRollover.registeredDefaults else { return nil }
        return setAmounts(for: month, in: load(defaults), calendar: calendar)
    }

    /// Records `budgets` as the amounts for the month containing `month` (replacing any earlier
    /// record for it) and drops months older than `keptMonths`.
    public static func record(_ budgets: [SpendCategory: Int], for month: Date, calendar: Calendar = .current) {
        guard let defaults = BudgetRollover.registeredDefaults else { return }
        let before = load(defaults)
        let after = recording(budgets, for: month, in: before, calendar: calendar)
        if after != before { defaults.set(after, forKey: storageKey) }
    }

    // MARK: Pure helpers

    public typealias Stored = [String: [String: Int]]

    public static func load(_ defaults: UserDefaults) -> Stored {
        defaults.dictionary(forKey: storageKey) as? Stored ?? [:]
    }

    public static func setAmounts(for month: Date, in stored: Stored, calendar: Calendar = .current) -> [SpendCategory: Int]? {
        stored[BudgetAlertPlanner.monthKey(for: month, calendar: calendar)].map(BudgetCalculator.decode)
    }

    public static func recording(_ budgets: [SpendCategory: Int], for month: Date, in stored: Stored,
                                 calendar: Calendar = .current) -> Stored {
        var stored = stored
        stored[BudgetAlertPlanner.monthKey(for: month, calendar: calendar)] = BudgetCalculator.encode(budgets)
        // "yyyy-MM" sorts by date, so the oldest come first.
        let keys = stored.keys.sorted()
        for key in keys.prefix(max(0, keys.count - keptMonths)) { stored[key] = nil }
        return stored
    }
}

extension WidgetSnapshot.Budgets {
    /// The budgets as they stand at `date`: unchanged within their month. In a later month (the
    /// widget's midnight entry on the 1st, before the app has written a new snapshot), nothing is
    /// spent yet and each limit is the set amount, plus last month's leftover (or less its
    /// overspend) for a budget that rolls over, the month straight after.
    public func current(at date: Date, calendar: Calendar = .current) -> WidgetSnapshot.Budgets {
        let thisMonth = SpendingInsights.month(containing: date, calendar: calendar).start
        guard thisMonth > month else { return self }
        let isNextMonth = calendar.date(byAdding: .month, value: 1, to: month).map {
            calendar.isDate($0, equalTo: thisMonth, toGranularity: .month)
        } ?? false
        return WidgetSnapshot.Budgets(month: thisMonth, entries: entries.map { entry in
            let set = entry.setMinor ?? entry.limitMinor
            let carry = isNextMonth && entry.rollsOver == true
                ? BudgetRollover.carriedMinor(setMinor: set, lastMonthSpentMinor: entry.spentMinor) : 0
            var next = entry
            next.limitMinor = BudgetRollover.limitMinor(setMinor: set, carriedMinor: carry)
            next.spentMinor = 0
            return next
        })
    }
}

extension WidgetSnapshot {
    /// `displayed(at:)`, with the budgets moved on to `date`'s month (see `Budgets.current(at:)`).
    public func displayedWithBudgets(at date: Date, calendar: Calendar = .current) -> WidgetSnapshot {
        var shown = displayed(at: date, calendar: calendar)
        shown.budgets = budgets?.current(at: date, calendar: calendar)
        return shown
    }
}
