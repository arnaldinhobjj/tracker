import Foundation

/// A question offered as a chip under the question box, chosen from the user's own summary so it
/// has something to answer. The app turns each one into words.
public enum SuggestedQuestion: Equatable, Sendable {
    /// "What changed this month?": this month has spending and there's a month before it.
    case whatChangedThisMonth
    /// "Where did my money go in November?": the latest finished month with spending.
    case whereDidMoneyGo(month: String)
    /// "How has Eating out changed lately?": the category that rose most last month, or else the
    /// biggest one.
    case categoryTrend(category: String)
    /// "Am I on track with my budgets this month?": only with budgets set.
    case budgetsOnTrack
    /// "Is this month higher than usual?": with at least three finished months to compare with.
    case comparedWithUsual
}

public enum SuggestedQuestions {
    public static let defaultLimit = 4

    /// The questions worth offering, most useful first; empty when there's no spending yet.
    public static func make(from summary: SpendingSummary, limit: Int = defaultLimit) -> [SuggestedQuestion] {
        let months = summary.months
        guard months.contains(where: { $0.totalGBP > 0 }) else { return [] }
        let current = months.last(where: \.isPartial)
        let finished = summary.finishedMonths.filter { $0.totalGBP > 0 }
        var questions: [SuggestedQuestion] = []

        if let current, current.totalGBP > 0, months.count >= 2 {
            questions.append(.whatChangedThisMonth)
        }
        if let last = finished.last {
            questions.append(.whereDidMoneyGo(month: last.month))
        }
        if months.filter({ $0.totalGBP > 0 }).count >= 2, let category = trendCategory(summary) {
            questions.append(.categoryTrend(category: category))
        }
        if !summary.budgets.isEmpty, current != nil {
            questions.append(.budgetsOnTrack)
        }
        if let current, current.totalGBP > 0, finished.count >= 3 {
            questions.append(.comparedWithUsual)
        }
        return Array(questions.prefix(max(0, limit)))
    }

    /// The category that rose most from the second-latest to the latest finished month; failing
    /// that, the biggest category in the latest month with spending.
    static func trendCategory(_ summary: SpendingSummary) -> String? {
        let finished = summary.finishedMonths
        if finished.count >= 2 {
            let last = finished[finished.count - 1]
            let before = finished[finished.count - 2]
            let rises = last.categories.map { category in
                (category.category, category.amountGBP - (before.categories.first { $0.category == category.category }?.amountGBP ?? 0))
            }
            if let top = rises.filter({ $0.1 > 0 }).max(by: { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 > $1.0 }) {
                return top.0
            }
        }
        return summary.months.last(where: { $0.totalGBP > 0 })?.categories
            .filter { $0.amountGBP > 0 }
            .max { $0.amountGBP != $1.amountGBP ? $0.amountGBP < $1.amountGBP : $0.category > $1.category }?
            .category
    }
}
