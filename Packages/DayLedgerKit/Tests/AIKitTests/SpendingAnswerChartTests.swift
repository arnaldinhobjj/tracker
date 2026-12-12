import XCTest
@testable import AIKit

private typealias Month = SpendingSummary.Month
private typealias Amount = SpendingSummary.CategoryAmount

private func month(_ key: String, partial: Bool = false, _ categories: [(String, Int)]) -> Month {
    Month(month: key, isPartial: partial, totalGBP: categories.reduce(0) { $0 + $1.1 },
          categories: categories.map { Amount(category: $0.0, amountGBP: $0.1) })
}

private func summary(_ months: [Month], budgets: [SpendingSummary.Budget] = []) -> SpendingSummary {
    SpendingSummary(today: "2024-03-06", currency: "GBP", months: months, budgets: budgets)
}

final class SpendingAnswerChartTests: XCTestCase {
    private let sample = summary([
        month("2024-01", [("Groceries", 200), ("Eating out", 40)]),
        month("2024-02", [("Groceries", 180), ("Eating out", 90), ("Coffee", 12)]),
        month("2024-03", partial: true, [("Groceries", 30)]),
    ])

    func testABreakdownIsTheMonthsCategoriesLargestFirst() throws {
        let chart = try XCTUnwrap(SpendingAnswerChart.make(kind: "breakdown", month: "2024-02", category: "", summary: sample))
        XCTAssertEqual(chart.kind, .breakdown)
        XCTAssertEqual(chart.month, "2024-02")
        XCTAssertEqual(chart.bars.map(\.key), ["Groceries", "Eating out", "Coffee"])
        XCTAssertEqual(chart.bars.map(\.amountGBP), [180, 90, 12])
        XCTAssertFalse(chart.bars.contains(where: \.isPartial))
    }

    func testABreakdownOfAnUnknownMonthUsesTheLatestWithSpendingAndNeedsTwoBars() throws {
        let latest = try XCTUnwrap(SpendingAnswerChart.breakdown(month: "", summary: summary([
            month("2024-02", [("Groceries", 180), ("Coffee", 12)]),
            month("2024-03", partial: true, []),
        ])))
        XCTAssertEqual(latest.month, "2024-02", "This month has nothing yet")
        XCTAssertNil(SpendingAnswerChart.breakdown(month: "2024-03", summary: sample), "One category isn't a breakdown")
        XCTAssertNil(SpendingAnswerChart.breakdown(month: nil, summary: summary([])))
    }

    func testSmallCategoriesAreAddedTogetherAfterFive() throws {
        let many = summary([month("2024-02", (1...8).map { ("C\($0)", 10 * $0) })])
        let chart = try XCTUnwrap(SpendingAnswerChart.breakdown(month: "2024-02", summary: many))
        XCTAssertEqual(chart.bars.count, SpendingAnswerChart.maxBreakdownBars)
        XCTAssertEqual(chart.bars.prefix(5).map(\.key), ["C8", "C7", "C6", "C5", "C4"])
        XCTAssertEqual(chart.bars.last, .init(key: "", amountGBP: 30 + 20 + 10, isRemainder: true))
    }

    func testATrendFollowsOneCategoryOrTheTotalOverTheLastSixMonths() throws {
        let eatingOut = try XCTUnwrap(SpendingAnswerChart.make(kind: "trend", month: "", category: "eating OUT", summary: sample))
        XCTAssertEqual(eatingOut.category, "Eating out", "The summary's own spelling")
        XCTAssertEqual(eatingOut.bars.map(\.key), ["2024-01", "2024-02", "2024-03"])
        XCTAssertEqual(eatingOut.bars.map(\.amountGBP), [40, 90, 0])
        XCTAssertEqual(eatingOut.bars.map(\.isPartial), [false, false, true])

        let total = try XCTUnwrap(SpendingAnswerChart.trend(category: "", summary: sample))
        XCTAssertNil(total.category)
        XCTAssertEqual(total.bars.map(\.amountGBP), [240, 282, 30])

        let year = summary((1...12).map { month(String(format: "2023-%02d", $0), [("Groceries", $0)]) })
        XCTAssertEqual(SpendingAnswerChart.trend(category: "total", summary: year)?.bars.map(\.key).first, "2023-07")
    }

    func testACategoryCalledTotalIsStillThatCategory() throws {
        let custom = summary([
            month("2024-01", [("Groceries", 200), ("Total", 5)]),
            month("2024-02", [("Groceries", 180), ("Total", 8)]),
        ])
        let chart = try XCTUnwrap(SpendingAnswerChart.trend(category: "Total", summary: custom))
        XCTAssertEqual(chart.category, "Total")
        XCTAssertEqual(chart.bars.map(\.amountGBP), [5, 8])
        XCTAssertNil(SpendingAnswerChart.trend(category: "", summary: custom)?.category, "Empty still means all spending")
    }

    func testNoChartForWhatTheSummaryDoesntHave() {
        XCTAssertNil(SpendingAnswerChart.trend(category: "Tesco", summary: sample), "Not a category")
        XCTAssertNil(SpendingAnswerChart.trend(category: "", summary: summary([month("2024-03", partial: true, [("Coffee", 4)])])),
                     "One month isn't a trend")
        XCTAssertNil(SpendingAnswerChart.make(kind: "none", month: "", category: "", summary: sample))
        XCTAssertNil(SpendingAnswerChart.make(kind: "pie", month: "2024-02", category: "", summary: sample))
        XCTAssertNil(SpendingAnswerChart.make(kind: nil, month: nil, category: nil, summary: sample))
    }

    func testTheParserKeepsTheAnswerWhenTheChartIsMissingOrUnusable() throws {
        let charted = try SpendingAnswerParser.chartedAnswer(
            #"{"answer":" Groceries were your biggest cost. ","chart":{"kind":"breakdown","month":"2024-02","category":""}}"#,
            summary: sample)
        XCTAssertEqual(charted.text, "Groceries were your biggest cost.")
        XCTAssertEqual(charted.chart?.bars.first?.amountGBP, 180, "From the summary, not the AI")

        XCTAssertNil(try SpendingAnswerParser.chartedAnswer(#"{"answer":"£90."}"#, summary: sample).chart, "Older servers")
        XCTAssertNil(try SpendingAnswerParser.chartedAnswer(#"{"answer":"£90.","chart":"bar"}"#, summary: sample).chart)
        XCTAssertNil(try SpendingAnswerParser.chartedAnswer(
            #"{"answer":"£90.","chart":{"kind":"trend","month":"","category":"Nowhere"}}"#, summary: sample).chart)
        XCTAssertThrowsError(try SpendingAnswerParser.chartedAnswer(#"{"chart":{"kind":"trend"}}"#, summary: sample))
    }

    func testTheBackendReturnsTheChartBuiltFromTheSummaryItSent() async throws {
        let reply = try JSONSerialization.data(withJSONObject: [
            "text": #"{"answer":"Eating out more than doubled.","chart":{"kind":"trend","month":"","category":"Eating out"}}"#,
        ])
        let provider = BackendAIProvider { _ in reply }
        let answer = try await provider.chartedAnswer("How has eating out changed?", summary: sample)
        XCTAssertEqual(answer.text, "Eating out more than doubled.")
        XCTAssertEqual(answer.chart?.kind, .trend)
        XCTAssertEqual(answer.chart?.bars.map(\.amountGBP), [40, 90, 0])
        let words = try await provider.answer("How has eating out changed?", summary: sample)
        XCTAssertEqual(words, "Eating out more than doubled.")
    }
}

final class SuggestedQuestionsTests: XCTestCase {
    func testQuestionsComeFromTheUsersOwnMonths() {
        let full = summary([
            month("2023-12", [("Groceries", 210)]),
            month("2024-01", [("Groceries", 200), ("Eating out", 40)]),
            month("2024-02", [("Groceries", 180), ("Eating out", 90), ("Coffee", 12)]),
            month("2024-03", partial: true, [("Groceries", 30)]),
        ], budgets: [.init(category: "Eating out", monthlyGBP: 100)])

        XCTAssertEqual(SuggestedQuestions.make(from: full, limit: 10), [
            .whatChangedThisMonth,
            .whereDidMoneyGo(month: "2024-02"),
            .categoryTrend(category: "Eating out"),
            .budgetsOnTrack,
            .comparedWithUsual,
        ])
        XCTAssertEqual(SuggestedQuestions.make(from: full).count, SuggestedQuestions.defaultLimit)
    }

    func testOnlyQuestionsThereIsDataFor() {
        XCTAssertEqual(SuggestedQuestions.make(from: summary([month("2024-03", partial: true, [])])), [], "Nothing spent yet")
        XCTAssertEqual(SuggestedQuestions.make(from: summary([month("2024-03", partial: true, [("Coffee", 4)])])), [],
                       "A first month has nothing to compare or look back on")
        XCTAssertEqual(SuggestedQuestions.make(from: summary([
            month("2024-02", [("Groceries", 180), ("Coffee", 12)]),
            month("2024-03", partial: true, []),
        ])), [.whereDidMoneyGo(month: "2024-02")], "No spending this month yet, no budgets, one month of data")
    }

    func testTheTrendFollowsTheBiggestRiseOrElseTheBiggestCategory() {
        XCTAssertEqual(SuggestedQuestions.trendCategory(summary([
            month("2024-01", [("Groceries", 200), ("Coffee", 10)]),
            month("2024-02", [("Groceries", 150), ("Coffee", 25), ("Travel", 14)]),
        ])), "Coffee", "Up £15, more than Travel's £14")
        XCTAssertEqual(SuggestedQuestions.trendCategory(summary([
            month("2024-01", [("Groceries", 200)]),
            month("2024-02", [("Groceries", 150), ("Coffee", 5)]),
            month("2024-03", partial: true, [("Groceries", 20), ("Travel", 60)]),
        ])), "Coffee")
        XCTAssertEqual(SuggestedQuestions.trendCategory(summary([
            month("2024-01", [("Groceries", 200)]),
            month("2024-02", [("Groceries", 150)]),
            month("2024-03", partial: true, [("Groceries", 20), ("Travel", 60)]),
        ])), "Travel", "Nothing rose: the biggest category in the latest month")
    }
}
