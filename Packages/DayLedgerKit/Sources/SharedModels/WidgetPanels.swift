import Foundation

/// What the large spending widget and the category widget show besides today's total. Worked out
/// from the snapshot the app wrote, at the time each timeline entry is shown, so a snapshot written
/// yesterday (or last month) never shows stale figures after midnight.
extension WidgetSnapshotStore {
    /// The widget that follows one spending category, chosen when the widget is edited.
    public static let categoryWidgetKind = "DayLedgerCategoryWidget"
}

extension WidgetSnapshot {
    /// How many budgets and upcoming payments the large widget lists.
    public static let largeWidgetRows = 3

    /// The month's budgets at `date`, the closest to their limit (or furthest over) first. In a new
    /// month, before the app has written fresh figures, each budget starts again with nothing spent.
    public func displayedBudgets(at date: Date, calendar: Calendar = .current) -> [BudgetStatus] {
        guard let budgets else { return [] }
        let isThisMonth = calendar.isDate(budgets.month, equalTo: date, toGranularity: .month)
        return budgets.statuses
            .map { isThisMonth ? $0 : BudgetStatus(category: $0.category, limitMinor: $0.limitMinor, spentMinor: 0) }
            .sorted { a, b in
                a.fraction != b.fraction ? a.fraction > b.fraction : a.category.rawValue < b.category.rawValue
            }
    }

    /// Regular payments still to come at `date`, soonest first. Payments due earlier today stay in.
    public func displayedUpcoming(at date: Date, calendar: Calendar = .current) -> [UpcomingPayment] {
        let today = calendar.startOfDay(for: date)
        return (upcoming ?? [])
            .filter { $0.date >= today }
            .sorted { a, b in a.date != b.date ? a.date < b.date : a.merchant < b.merchant }
    }

    /// One category's spending at `date`: today, this month and its budget.
    public func categoryFigures(for category: SpendCategory, at date: Date,
                                calendar: Calendar = .current) -> CategoryFigures {
        let isToday = calendar.isDate(day, inSameDayAs: date)
        let todayMinor = isToday ? max(0, todayByCategory?[category.rawValue] ?? 0) : 0
        let budget = displayedBudgets(at: date, calendar: calendar).first { $0.category == category }

        // The month's net spending, which refunds earlier in the month can bring below today's.
        let monthMinor: Int
        if let monthTotal, let byCategory = monthTotal.byCategory,
           calendar.isDate(monthTotal.month, equalTo: date, toGranularity: .month) {
            monthMinor = max(0, byCategory[category.rawValue] ?? 0)
        } else if let budget {
            // Snapshots from versions before the per-category totals still carry the budget's
            // figure (which `displayedBudgets` has already reset in a new month).
            monthMinor = max(0, budget.spentMinor)
        } else {
            // Nothing for this month at all: today's spending is the least it can be.
            monthMinor = todayMinor
        }

        return CategoryFigures(category: category, todayMinor: todayMinor, monthMinor: monthMinor, budget: budget)
    }

    /// The categories the category widget can follow: everything that counts as spending.
    public static var categoryWidgetChoices: [SpendCategory] { BudgetCalculator.budgetableCategories }

    /// A full snapshot for the widget gallery and previews: today, budgets and upcoming payments.
    public static var largePlaceholder: WidgetSnapshot {
        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let month = SpendingInsights.month(containing: now, calendar: calendar).start
        var snapshot = placeholder
        snapshot.budgets = Budgets(month: month, entries: [
            .init(category: SpendCategory.eatingOut.rawValue, limitMinor: 15_000, spentMinor: 12_840),
            .init(category: SpendCategory.groceries.rawValue, limitMinor: 30_000, spentMinor: 17_250),
            .init(category: SpendCategory.coffee.rawValue, limitMinor: 4_000, spentMinor: 1_360),
        ])
        snapshot.upcoming = [
            UpcomingPayment(merchant: "Netflix", amountMinor: 1_099,
                            date: calendar.date(byAdding: .day, value: 1, to: today) ?? today),
            UpcomingPayment(merchant: "Spotify", amountMinor: 1_199,
                            date: calendar.date(byAdding: .day, value: 3, to: today) ?? today),
            UpcomingPayment(merchant: "PureGym", amountMinor: 2_499,
                            date: calendar.date(byAdding: .day, value: 5, to: today) ?? today),
        ]
        snapshot.monthTotal = MonthTotal(month: month, spentMinor: 48_310, byCategory: [
            SpendCategory.eatingOut.rawValue: 12_840,
            SpendCategory.groceries.rawValue: 17_250,
            SpendCategory.coffee.rawValue: 1_360,
        ])
        snapshot.todayByCategory = [
            SpendCategory.groceries.rawValue: 1_287,
            SpendCategory.eatingOut.rawValue: 645,
            SpendCategory.coffee.rawValue: 340,
        ]
        return snapshot
    }
}

/// One category's spending, as the category widget shows it.
public struct CategoryFigures: Equatable, Sendable {
    public var category: SpendCategory
    public var todayMinor: Int
    public var monthMinor: Int
    /// The category's budget this month, if it has one.
    public var budget: BudgetStatus?

    public init(category: SpendCategory, todayMinor: Int, monthMinor: Int, budget: BudgetStatus?) {
        self.category = category
        self.todayMinor = todayMinor
        self.monthMinor = monthMinor
        self.budget = budget
    }
}
