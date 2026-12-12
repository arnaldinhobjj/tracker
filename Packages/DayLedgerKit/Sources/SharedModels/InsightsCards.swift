import Foundation

/// The cards Insights is grouped into, in the order they are shown. Each card shows a few key
/// figures; its "See all" page holds every figure of the group.
public enum InsightsCard: String, CaseIterable, Sendable, Identifiable {
    case thisMonth
    case categories
    case habits
    case budgets
    case regularPayments

    public var id: String { rawValue }
}

/// The first few rows of a list shown on a card, and how many more its "See all" page holds.
public struct CardPreview<Item> {
    public var shown: [Item]
    public var hiddenCount: Int

    public init(shown: [Item], hiddenCount: Int) {
        self.shown = shown
        self.hiddenCount = hiddenCount
    }
}

extension CardPreview: Equatable where Item: Equatable {}
extension CardPreview: Sendable where Item: Sendable {}

/// The Categories card: the biggest categories and what the rest came to.
public struct CategoryCardSummary: Hashable, Sendable {
    /// The biggest categories, biggest first.
    public var shown: [CategorySpend]
    /// How many categories with spending aren't shown.
    public var otherCount: Int
    /// What the categories not shown came to together.
    public var otherMinor: Int
    /// All categories together (the bars are shares of this).
    public var totalMinor: Int

    public init(shown: [CategorySpend], otherCount: Int, otherMinor: Int, totalMinor: Int) {
        self.shown = shown
        self.otherCount = otherCount
        self.otherMinor = otherMinor
        self.totalMinor = totalMinor
    }
}

/// The Budgets card: the budgets that most need a look, and how many are in each state.
public struct BudgetCardSummary: Hashable, Sendable {
    /// Over budget first (most over first), then close to the limit, then the rest; most used first.
    public var shown: [BudgetStatus]
    /// How many budgets aren't shown.
    public var hiddenCount: Int
    public var overCount: Int
    public var nearLimitCount: Int
    public var onTrackCount: Int

    public init(shown: [BudgetStatus], hiddenCount: Int, overCount: Int, nearLimitCount: Int, onTrackCount: Int) {
        self.shown = shown
        self.hiddenCount = hiddenCount
        self.overCount = overCount
        self.nearLimitCount = nearLimitCount
        self.onTrackCount = onTrackCount
    }
}

/// The Habits card: when the money usually goes.
public struct HabitsCardSummary: Hashable, Sendable {
    /// A day at the weekend against a weekday.
    public struct WeekendComparison: Hashable, Sendable {
        public var weekendPerDayMinor: Int
        public var weekdayPerDayMinor: Int

        public init(weekendPerDayMinor: Int, weekdayPerDayMinor: Int) {
            self.weekendPerDayMinor = weekendPerDayMinor
            self.weekdayPerDayMinor = weekdayPerDayMinor
        }
    }

    /// The day of the week with the highest average; nil without any spending.
    public var busiestWeekday: WeekdaySpend?
    /// The part of the day the most went in; nil when no payment has a time.
    public var busiestPart: TimeOfDaySpend?
    /// Nil until both a weekend day and a weekday have been counted.
    public var weekend: WeekendComparison?

    public init(busiestWeekday: WeekdaySpend?, busiestPart: TimeOfDaySpend?, weekend: WeekendComparison?) {
        self.busiestWeekday = busiestWeekday
        self.busiestPart = busiestPart
        self.weekend = weekend
    }

    /// Nothing to show: the card is left out.
    public var isEmpty: Bool { busiestWeekday == nil && busiestPart == nil && weekend == nil }
}

public enum InsightsCards {
    /// How many rows a card lists before "See all".
    public static let previewLimit = 3

    /// The first `limit` items, and how many are left for the "See all" page.
    public static func preview<Item>(_ items: [Item], limit: Int = previewLimit) -> CardPreview<Item> {
        let shown = Array(items.prefix(max(0, limit)))
        return CardPreview(shown: shown, hiddenCount: items.count - shown.count)
    }

    /// The biggest categories for the Categories card. Categories without spending (refunds can
    /// take one to nothing or below) are neither shown nor counted as "other".
    public static func categories(_ byCategory: [CategorySpend], limit: Int = previewLimit) -> CategoryCardSummary {
        let spent = byCategory.enumerated()
            .filter { $0.element.amountMinor > 0 }
            // Biggest first; the same amount keeps the order it came in.
            .sorted { ($0.element.amountMinor, -$0.offset) > ($1.element.amountMinor, -$1.offset) }
            .map(\.element)
        let shown = Array(spent.prefix(max(0, limit)))
        let rest = spent.dropFirst(shown.count)
        return CategoryCardSummary(shown: shown, otherCount: rest.count, otherMinor: rest.reduce(0) { $0 + $1.amountMinor },
                                   totalMinor: spent.reduce(0) { $0 + $1.amountMinor })
    }

    /// The budgets for the Budgets card: the ones over first, then the ones close to their limit.
    public static func budgets(_ statuses: [BudgetStatus], limit: Int = previewLimit) -> BudgetCardSummary {
        func rank(_ level: BudgetStatus.Level) -> Int {
            switch level {
            case .over: 0
            case .nearLimit: 1
            case .onTrack: 2
            }
        }
        let ordered = statuses.sorted { first, second in
            if rank(first.level) != rank(second.level) { return rank(first.level) < rank(second.level) }
            if first.level == .over, first.remainingMinor != second.remainingMinor {
                return first.remainingMinor < second.remainingMinor
            }
            if first.fraction != second.fraction { return first.fraction > second.fraction }
            return first.category.rawValue < second.category.rawValue
        }
        let shown = Array(ordered.prefix(max(0, limit)))
        return BudgetCardSummary(shown: shown, hiddenCount: ordered.count - shown.count,
                                 overCount: statuses.filter { $0.level == .over }.count,
                                 nearLimitCount: statuses.filter { $0.level == .nearLimit }.count,
                                 onTrackCount: statuses.filter { $0.level == .onTrack }.count)
    }

    /// The key habits: the dearest day of the week, the part of the day most goes in, and a weekend
    /// day against a weekday.
    public static func habits(weekdayAverages: [WeekdaySpend], timeOfDay: [TimeOfDaySpend],
                              weekendSplit: WeekendSplit?) -> HabitsCardSummary {
        // The first of equals wins, so a tie goes to the earlier day (or part of the day).
        let weekday = weekdayAverages.filter { $0.averageMinor > 0 }
            .reduce(nil as WeekdaySpend?) { best, day in best.map { day.averageMinor > $0.averageMinor ? day : $0 } ?? day }
        let part = timeOfDay.filter { $0.paymentCount > 0 }
            .reduce(nil as TimeOfDaySpend?) { best, part in best.map { part.amountMinor > $0.amountMinor ? part : $0 } ?? part }
        var weekend: HabitsCardSummary.WeekendComparison?
        if let split = weekendSplit, split.weekendMinor + split.weekdayMinor > 0,
           let weekendDay = split.weekendPerDayMinor, let weekday = split.weekdayPerDayMinor {
            weekend = .init(weekendPerDayMinor: weekendDay, weekdayPerDayMinor: weekday)
        }
        return HabitsCardSummary(busiestWeekday: weekday, busiestPart: part, weekend: weekend)
    }
}
