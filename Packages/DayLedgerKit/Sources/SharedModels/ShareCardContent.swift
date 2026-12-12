import Foundation

/// What a shareable image of a recap screen or the under-budget streak may show.
///
/// A share card leaves the app, so it carries only percentages, counts of days and category
/// names: never an amount of money, a merchant or a balance. Each case holds just those values,
/// so an amount can't reach the image by accident (there is nowhere to put one).
public enum ShareCardContent: Hashable, Sendable {
    /// The month's spending against the month before, as a whole percentage (-12 is 12% less).
    /// Nil without a month before to compare with, or when that month had no spending.
    case monthTotal(month: DateInterval, changePercent: Int?, noSpendDays: Int)
    /// The top category and its share of the month, as a whole percentage.
    case topCategory(month: DateInterval, category: SpendCategory, sharePercent: Int)
    /// The lightest spending day and the days with nothing spent.
    case bestDay(month: DateInterval, day: Date, noSpendDays: Int)
    /// The month's longest run of good days.
    case monthStreak(month: DateInterval, kind: MonthlyRecap.Streak.Kind, days: Int)
    /// The category that moved most, as a whole percentage of what was spent on it the month
    /// before. Nil when nothing was spent on it then (new this month).
    case biggestChange(month: DateInterval, category: SpendCategory, changePercent: Int?)
    /// The under-budget streak on Today, with how many of its badges are earned.
    case streak(currentDays: Int, bestDays: Int, badgesEarned: Int, badgeCount: Int)

    /// The card for one screen of a recap. Nil in sample-data mode (sample figures are never
    /// shared) or when the recap has nothing for that screen.
    public static func recap(_ recap: MonthlyRecap, page: MonthlyRecap.Page, isSampleData: Bool) -> ShareCardContent? {
        guard !isSampleData else { return nil }
        let month = recap.month
        switch page {
        case .total:
            let change: Int? = recap.previousTotalMinor.flatMap { previous in
                previous > 0 ? percent(recap.totalMinor - previous, of: previous) : nil
            }
            return .monthTotal(month: month, changePercent: change, noSpendDays: recap.noSpendDays)
        case .topCategory:
            guard let top = recap.topCategory, let share = recap.topCategoryShare else { return nil }
            return .topCategory(month: month, category: top.category, sharePercent: Int((share * 100).rounded()))
        case .bestDay:
            guard let day = recap.bestDay else { return nil }
            return .bestDay(month: month, day: day.day, noSpendDays: recap.noSpendDays)
        case .streak:
            guard let streak = recap.streak else { return nil }
            return .monthStreak(month: month, kind: streak.kind, days: streak.days)
        case .biggestChange:
            guard let change = recap.biggestChange else { return nil }
            let percentChange = change.previousMinor > 0 ? percent(change.changeMinor, of: change.previousMinor) : nil
            return .biggestChange(month: month, category: change.category, changePercent: percentChange)
        }
    }

    /// The card for the under-budget streak. Nil in sample-data mode, or before there has been
    /// any run to share.
    public static func streak(_ milestones: StreakMilestones, isSampleData: Bool) -> ShareCardContent? {
        guard !isSampleData, milestones.bestDays > 0 else { return nil }
        return .streak(currentDays: milestones.currentDays, bestDays: milestones.bestDays,
                       badgesEarned: milestones.earnedCount, badgeCount: StreakMilestones.badgeDays.count)
    }

    /// The recap month the card is about. Nil for the streak.
    public var month: DateInterval? {
        switch self {
        case .monthTotal(let month, _, _), .topCategory(let month, _, _), .bestDay(let month, _, _),
             .monthStreak(let month, _, _), .biggestChange(let month, _, _):
            month
        case .streak:
            nil
        }
    }

    /// `part` as a whole percentage of `whole`, rounded half away from zero. `whole` must be positive.
    static func percent(_ part: Int, of whole: Int) -> Int {
        Int((Double(part) / Double(whole) * 100).rounded())
    }
}
