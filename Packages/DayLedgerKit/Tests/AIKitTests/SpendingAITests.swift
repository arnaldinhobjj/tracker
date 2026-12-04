import XCTest
@testable import AIKit
import Networking
import SharedModels

final class SpendingSummaryTests: XCTestCase {
    private func spend(_ id: String, _ merchant: String, _ minor: Int, _ category: SpendCategory, _ date: Date,
                       direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: id, accountID: "acc-123", merchant: merchant, rawDescription: "\(merchant.uppercased()) REF 998877",
                        amountMinor: minor, direction: direction, bankCategory: bankCategory, category: category,
                        timestamp: date, hasTime: true, isPending: false)
    }

    func testMonthlyTotalsPerCategoryInWholePoundsAndNothingElse() throws {
        let builder = SpendingSummaryBuilder(monthCount: 12, calendar: .london)
        let now = londonDate(2024, 3, 6, 12)
        let transactions = [
            spend("1", "Tesco", 4_249, .groceries, londonDate(2024, 1, 10)),
            spend("2", "Dishoom", 6_051, .eatingOut, londonDate(2024, 2, 3)),
            spend("3", "Tesco", 1_000, .groceries, londonDate(2024, 2, 20)),
            spend("4", "Salary", 250_000, .income, londonDate(2024, 2, 25), direction: .credit, bankCategory: "CREDIT"),
            spend("5", "Pret", 450, .coffee, londonDate(2024, 3, 5)),
        ]

        let summary = builder.build(transactions: transactions, budgets: [.eatingOut: 10_000, .coffee: 0], now: now)

        XCTAssertEqual(summary.today, "2024-03-06")
        XCTAssertEqual(summary.months.map(\.month), ["2024-01", "2024-02", "2024-03"], "Starts at the first month with data")
        XCTAssertEqual(summary.months.map(\.isPartial), [false, false, true])
        XCTAssertEqual(summary.months[1].totalGBP, 71, "£60.51 + £10.00, income left out")
        XCTAssertEqual(summary.months[1].categories.map(\.category), ["Eating out", "Groceries"])
        XCTAssertEqual(summary.months[1].categories.map(\.amountGBP), [61, 10])
        XCTAssertEqual(summary.budgets, [SpendingSummary.Budget(category: "Eating out", monthlyGBP: 100)])
        XCTAssertEqual(summary.finishedMonths.count, 2)

        let json = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        for secret in ["Tesco", "Dishoom", "acc-123", "998877", "Salary", "2500"] {
            XCTAssertFalse(json.contains(secret), "\(secret) must not be sent")
        }
    }

    func testAtMostTwelveFinishedMonthsPlusTheCurrentOne() {
        let builder = SpendingSummaryBuilder(monthCount: 12, calendar: .london)
        let summary = builder.build(transactions: [spend("old", "Tesco", 100, .groceries, londonDate(2020, 1, 1))],
                                    budgets: [:], now: londonDate(2024, 3, 6))
        XCTAssertEqual(summary.months.count, 13)
        XCTAssertEqual(summary.months.first?.month, "2023-03")
        XCTAssertTrue(builder.build(transactions: [], budgets: [:], now: londonDate(2024, 3, 6)).finishedMonths.isEmpty)
    }
}

final class SpendingAnswerParserTests: XCTestCase {
    func testAnswersAndReviewsAreTrimmedAndRequired() throws {
        XCTAssertEqual(try SpendingAnswerParser.answer(#"{"answer":"  You spent £61 eating out.  "}"#), "You spent £61 eating out.")
        XCTAssertThrowsError(try SpendingAnswerParser.answer(#"{"answer":"  "}"#))
        XCTAssertThrowsError(try SpendingAnswerParser.answer("not json"))

        let review = try SpendingAnswerParser.review(#"{"headline":"February: £71.","points":["Eating out up £20.", " ", "Try a weekly limit."]}"#,
                                                     month: "2024-02")
        XCTAssertEqual(review, MonthlyReview(month: "2024-02", headline: "February: £71.", points: ["Eating out up £20.", "Try a weekly limit."]))
        XCTAssertThrowsError(try SpendingAnswerParser.review(#"{"headline":"","points":[]}"#, month: "2024-02"))
    }

    func testBudgetSuggestionsKeepOnlyKnownBudgetableCategoriesInRange() throws {
        let text = #"""
        {"budgets":[
          {"category":"Eating out","monthlyGBP":120,"reason":"Usually £130."},
          {"category":"groceries","monthlyGBP":300,"reason":"Steady."},
          {"category":"Eating out","monthlyGBP":90,"reason":"Duplicate."},
          {"category":"Income","monthlyGBP":2000,"reason":"Not spending."},
          {"category":"Holidays","monthlyGBP":50,"reason":"Unknown."},
          {"category":"Coffee","monthlyGBP":0,"reason":"Zero."},
          {"category":"Shopping","monthlyGBP":1000000,"reason":"Too much."}
        ]}
        """#
        let budgets = try SpendingAnswerParser.budgets(text)
        XCTAssertEqual(budgets.map(\.category), [.eatingOut, .groceries])
        XCTAssertEqual(budgets.map(\.amountMinor), [12_000, 30_000])
    }

    func testCategorySuggestionsOnlyForMerchantsAskedAbout() throws {
        let text = #"""
        {"suggestions":[
          {"merchant":"PURE GYM","category":"Health & fitness"},
          {"merchant":"PURE GYM","category":"Shopping"},
          {"merchant":"Somewhere else","category":"Shopping"},
          {"merchant":"Deliveroo","category":"Eating out"},
          {"merchant":"Mystery","category":"Other"},
          {"merchant":"J Smith","category":"Transfer"}
        ]}
        """#
        let suggestions = try SpendingAnswerParser.categories(text, merchants: ["PURE GYM", "Deliveroo", "Mystery", "J Smith"])
        XCTAssertEqual(suggestions, [CategorySuggestion(merchant: "PURE GYM", category: .health),
                                     CategorySuggestion(merchant: "Deliveroo", category: .eatingOut)])
    }
}

final class BackendSpendingAITests: XCTestCase {
    private final class Recorder: @unchecked Sendable {
        var bodies: [[String: Any]] = []
    }

    private let summary = SpendingSummary(today: "2024-03-06", currency: "GBP", months: [
        .init(month: "2024-02", isPartial: false, totalGBP: 71, categories: [.init(category: "Eating out", amountGBP: 61)]),
    ], budgets: [])

    private func provider(replying text: String, into recorder: Recorder) throws -> BackendAIProvider {
        let reply = try JSONSerialization.data(withJSONObject: ["text": text])
        return BackendAIProvider { body in
            recorder.bodies.append(try JSONSerialization.jsonObject(with: body) as? [String: Any] ?? [:])
            return reply
        }
    }

    func testEachRequestNamesItsKindAndSendsOnlyWhatItNeeds() async throws {
        let recorder = Recorder()

        let answer = try await provider(replying: #"{"answer":"£61."}"#, into: recorder)
            .answer("  How much on eating out?  ", summary: summary)
        XCTAssertEqual(answer, "£61.")
        XCTAssertEqual(recorder.bodies[0]["kind"] as? String, "question")
        XCTAssertEqual(recorder.bodies[0]["question"] as? String, "How much on eating out?")
        XCTAssertNil(recorder.bodies[0]["month"])

        let review = try await provider(replying: #"{"headline":"h","points":["p"]}"#, into: recorder)
            .review(month: "2024-02", summary: summary)
        XCTAssertEqual(review.month, "2024-02")
        XCTAssertEqual(Set(recorder.bodies[1].keys), ["kind", "summary", "month"])

        _ = try await provider(replying: #"{"budgets":[]}"#, into: recorder).suggestBudgets(summary: summary)
        XCTAssertEqual(Set(recorder.bodies[2].keys), ["kind", "summary"])

        let merchants = (0..<50).map { "Shop \($0)" }
        _ = try await provider(replying: #"{"suggestions":[]}"#, into: recorder).suggestCategories(for: merchants)
        XCTAssertEqual(Set(recorder.bodies[3].keys), ["kind", "merchants", "categories"], "No summary with merchant names")
        XCTAssertEqual((recorder.bodies[3]["merchants"] as? [String])?.count, SpendingAILimits.maxMerchants)
        XCTAssertFalse((recorder.bodies[3]["categories"] as? [String] ?? []).contains("Other"))
    }

    func testNoRequestWithoutMerchants() async throws {
        let recorder = Recorder()
        let suggestions = try await provider(replying: "{}", into: recorder).suggestCategories(for: [])
        XCTAssertTrue(suggestions.isEmpty)
        XCTAssertTrue(recorder.bodies.isEmpty)
    }
}
