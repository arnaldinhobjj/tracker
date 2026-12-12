import Foundation

/// An answer to a question about spending, with the small chart that goes with it (if any).
public struct ChartedSpendingAnswer: Equatable, Sendable {
    public var text: String
    public var chart: SpendingAnswerChart?

    public init(text: String, chart: SpendingAnswerChart? = nil) {
        self.text = text
        self.chart = chart
    }
}

/// A chart drawn under an answer. The AI only says which chart fits ("breakdown" of a month or
/// "trend" of a category); every figure comes from the same `SpendingSummary` the AI was sent,
/// so a chart can never show a number the user's own data doesn't have.
public struct SpendingAnswerChart: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// One month's spending by category.
        case breakdown
        /// Total spending, or one category, month by month.
        case trend
    }

    public struct Bar: Equatable, Sendable, Identifiable {
        /// A category name (breakdown) or a "YYYY-MM" month (trend).
        public var key: String
        public var amountGBP: Int
        /// The current month, so far.
        public var isPartial: Bool
        /// The smaller categories added together (breakdown only).
        public var isRemainder: Bool
        public var id: String { key }

        public init(key: String, amountGBP: Int, isPartial: Bool = false, isRemainder: Bool = false) {
            self.key = key
            self.amountGBP = amountGBP
            self.isPartial = isPartial
            self.isRemainder = isRemainder
        }
    }

    public var kind: Kind
    /// The month a breakdown is about ("YYYY-MM").
    public var month: String?
    /// The category a trend follows; nil for total spending.
    public var category: String?
    public var bars: [Bar]

    /// Bars in a breakdown, the last one being "everything else" when there are more categories.
    public static let maxBreakdownBars = 6
    /// The most recent months in a trend.
    public static let maxTrendMonths = 6

    public init(kind: Kind, month: String? = nil, category: String? = nil, bars: [Bar]) {
        self.kind = kind
        self.month = month
        self.category = category
        self.bars = bars
    }

    /// The chart the AI asked for, built from `summary`; nil when it doesn't apply or there's too
    /// little to draw (fewer than two bars, or nothing spent).
    public static func make(kind: String?, month: String?, category: String?, summary: SpendingSummary) -> SpendingAnswerChart? {
        switch kind.flatMap(Kind.init(rawValue:)) {
        case .breakdown?: breakdown(month: month, summary: summary)
        case .trend?: trend(category: category, summary: summary)
        case nil: nil
        }
    }

    /// `month`'s categories, largest first. With no (or an unknown) month: the latest month with
    /// spending.
    public static func breakdown(month: String?, summary: SpendingSummary) -> SpendingAnswerChart? {
        let wanted = month?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let chosen = summary.months.first(where: { $0.month == wanted && $0.totalGBP > 0 })
            ?? summary.months.last(where: { $0.totalGBP > 0 }) else { return nil }
        let sorted = chosen.categories
            .filter { $0.amountGBP > 0 }
            .sorted { $0.amountGBP != $1.amountGBP ? $0.amountGBP > $1.amountGBP : $0.category < $1.category }
        var bars = sorted.map { Bar(key: $0.category, amountGBP: $0.amountGBP, isPartial: chosen.isPartial) }
        if bars.count > maxBreakdownBars {
            let rest = bars[(maxBreakdownBars - 1)...].reduce(0) { $0 + $1.amountGBP }
            bars = Array(bars.prefix(maxBreakdownBars - 1))
                + [Bar(key: "", amountGBP: rest, isPartial: chosen.isPartial, isRemainder: true)]
        }
        guard bars.count >= 2 else { return nil }
        return SpendingAnswerChart(kind: .breakdown, month: chosen.month, bars: bars)
    }

    /// The last few months of one category (matched without regard to case), or of total
    /// spending when `category` is empty or "total". Nil for a category the summary doesn't have.
    public static func trend(category: String?, summary: SpendingSummary) -> SpendingAnswerChart? {
        let wanted = category?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let months = summary.months.suffix(maxTrendMonths)
        // A category the summary has wins, so a custom category called "Total" is still itself.
        let known = summary.months.flatMap { $0.categories.map(\.category) } + summary.budgets.map(\.category)
        let name: String?
        if let match = known.first(where: { !wanted.isEmpty && $0.caseInsensitiveCompare(wanted) == .orderedSame }) {
            name = match
        } else if wanted.isEmpty || wanted.caseInsensitiveCompare("total") == .orderedSame {
            name = nil
        } else {
            return nil
        }
        let bars = months.map { month in
            Bar(key: month.month,
                amountGBP: name.map { name in month.categories.first { $0.category == name }?.amountGBP ?? 0 } ?? month.totalGBP,
                isPartial: month.isPartial)
        }
        guard bars.count >= 2, bars.contains(where: { $0.amountGBP > 0 }) else { return nil }
        return SpendingAnswerChart(kind: .trend, category: name, bars: bars)
    }
}

extension SpendingAnswerParser {
    /// The answer, plus the chart it names (built from `summary`). A missing or unusable chart
    /// just means no chart; a missing answer is still an error.
    public static func chartedAnswer(_ text: String, summary: SpendingSummary) throws -> ChartedSpendingAnswer {
        let answer = try answer(text)
        struct Payload: Decodable {
            struct Chart: Decodable { let kind: String?; let month: String?; let category: String? }
            let chart: Chart?
        }
        let chart = ProposalParser.extractJSON(from: text).data(using: .utf8)
            .flatMap { try? JSONDecoder().decode(Payload.self, from: $0) }?.chart
        return ChartedSpendingAnswer(
            text: answer,
            chart: chart.flatMap { SpendingAnswerChart.make(kind: $0.kind, month: $0.month, category: $0.category, summary: summary) }
        )
    }
}
