import Foundation

/// The under-budget streak as Today's streak card shows it: the run so far, the best run, and the
/// badges for reaching 7, 30 and 100 days.
///
/// A badge is earned once the best run has reached its length, and stays earned when a later run
/// is shorter (for as long as the best run is within the history the streak is worked out from).
public struct StreakMilestones: Hashable, Sendable {
    /// The run lengths that earn a badge, shortest first.
    public static let badgeDays = [7, 30, 100]

    public struct Badge: Hashable, Sendable, Identifiable {
        /// The run length this badge is for.
        public var days: Int
        /// The best run has reached `days`.
        public var isEarned: Bool
        /// The run going on now has reached `days` (always false when the badge isn't earned).
        public var isHeldNow: Bool

        public var id: Int { days }

        public init(days: Int, isEarned: Bool, isHeldNow: Bool) {
            self.days = days
            self.isEarned = isEarned
            self.isHeldNow = isHeldNow
        }
    }

    /// Finished days in a row within the allowance, ending yesterday. Zero once today is over.
    public var currentDays: Int
    /// The longest run. Never less than `currentDays`.
    public var bestDays: Int
    /// Today hasn't gone over its allowance yet, so the run can still grow.
    public var isTodaySafe: Bool

    public init(currentDays: Int, bestDays: Int, isTodaySafe: Bool) {
        self.currentDays = max(0, currentDays)
        self.bestDays = max(0, bestDays, currentDays)
        self.isTodaySafe = isTodaySafe
    }

    public init(_ streak: UnderBudgetStreak) {
        self.init(currentDays: streak.currentDays, bestDays: streak.bestDays, isTodaySafe: streak.isTodaySafe)
    }

    public init(_ streak: WidgetSnapshot.Streak) {
        self.init(currentDays: streak.currentDays, bestDays: streak.bestDays, isTodaySafe: streak.isTodaySafe)
    }

    /// The milestones up to `now`, from the same history and rules as the streak widget, so both
    /// show the same run. Nil without budgets, or without any transaction up to `now`.
    public static func make(from transactions: [BankTransaction], budgets: [SpendCategory: Int], now: Date,
                            countingFrom: Date? = nil, calendar: Calendar = .current,
                            rollover: Set<SpendCategory> = []) -> StreakMilestones? {
        WidgetSnapshot.Streak.make(from: transactions, budgets: budgets, now: now, countingFrom: countingFrom,
                                   calendar: calendar, rollover: rollover).map(StreakMilestones.init)
    }

    /// One badge per entry in `badgeDays`, shortest first.
    public var badges: [Badge] {
        Self.badgeDays.map { Badge(days: $0, isEarned: bestDays >= $0, isHeldNow: currentDays >= $0) }
    }

    /// How many badges have been earned.
    public var earnedCount: Int { badges.filter(\.isEarned).count }

    /// The run going on now is the longest so far (and there is one).
    public var isBestRun: Bool { currentDays > 0 && currentDays == bestDays }

    /// The length of the shortest badge not earned yet. Nil once all are earned.
    public var nextBadgeDays: Int? { Self.badgeDays.first { bestDays < $0 } }

    /// How many more days the run going on now needs to earn the next badge. Nil once all are earned.
    public var daysToNextBadge: Int? { nextBadgeDays.map { $0 - currentDays } }

    /// How far the run going on now is towards the next badge, from 0 to 1. Nil once all are earned.
    public var progressToNextBadge: Double? {
        nextBadgeDays.map { min(1, max(0, Double(currentDays) / Double($0))) }
    }
}
