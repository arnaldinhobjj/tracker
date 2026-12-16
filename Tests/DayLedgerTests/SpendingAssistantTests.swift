import AIKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class SpendingAssistantTests: XCTestCase {
    private final class FakeSpendingAI: SpendingAIProvider, @unchecked Sendable {
        var summaries: [SpendingSummary] = []
        var questions: [String] = []
        var reviewedMonths: [String] = []
        var merchantsAsked: [[String]] = []
        var budgets: [BudgetSuggestion] = []
        var categories: [CategorySuggestion] = []
        var failure: AIError?
        /// The chart kind the "AI" names in its answer ("breakdown", "trend" or nil).
        var chartKind: String?

        func answer(_ question: String, summary: SpendingSummary) async throws -> String {
            if let failure { throw failure }
            questions.append(question)
            summaries.append(summary)
            return "You spent £61 eating out."
        }

        func chartedAnswer(_ question: String, summary: SpendingSummary) async throws -> ChartedSpendingAnswer {
            let text = try await answer(question, summary: summary)
            return ChartedSpendingAnswer(text: text, chart: SpendingAnswerChart.make(kind: chartKind, month: "2024-02", category: "", summary: summary))
        }

        func review(month: String, summary: SpendingSummary) async throws -> MonthlyReview {
            if let failure { throw failure }
            reviewedMonths.append(month)
            summaries.append(summary)
            return MonthlyReview(month: month, headline: "A quiet month.", points: ["Eating out down £20."])
        }

        func suggestBudgets(summary: SpendingSummary) async throws -> [BudgetSuggestion] {
            if let failure { throw failure }
            summaries.append(summary)
            return budgets
        }

        func suggestCategories(for merchants: [String]) async throws -> [CategorySuggestion] {
            if let failure { throw failure }
            merchantsAsked.append(merchants)
            return categories
        }
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: 12))!
    }

    private func transaction(_ id: String, _ merchant: String, _ minor: Int, _ category: SpendCategory, _ day: Date) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc-1", merchant: merchant, rawDescription: merchant.uppercased(), amountMinor: minor,
                        direction: .debit, bankCategory: "PURCHASE", category: category, timestamp: day, hasTime: true, isPending: false)
    }

    private struct Fixture {
        let assistant: SpendingAssistant
        let ai: FakeSpendingAI
        let settings: AppSettings
        let defaults: UserDefaults
        let repository: TransactionRepository
    }

    private func makeFixture(now: Date, transactions: [BankTransaction] = [], aiOn: Bool = true, pro: Bool = true,
                             onDevice: OnDeviceReviewWriter = .unavailable) throws -> Fixture {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply(transactions, refreshedAccountIDs: [], now: now)
        let defaults = UserDefaults(suiteName: "assistant.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        settings.aiAssistantEnabled = aiOn
        let ai = FakeSpendingAI()
        let assistant = SpendingAssistant(repository: repository, settings: settings, provider: ai, canUseAI: { pro },
                                          calendar: calendar, now: { now }, onDevice: onDevice)
        return Fixture(assistant: assistant, ai: ai, settings: settings, defaults: defaults, repository: repository)
    }

    func testNothingIsSentUnlessAIIsOnWithPro() async throws {
        for (aiOn, pro) in [(false, true), (true, false)] {
            let fixture = try makeFixture(now: date(3, 6), aiOn: aiOn, pro: pro)
            XCTAssertFalse(fixture.assistant.isAvailable)
            fixture.assistant.question = "How much?"
            await fixture.assistant.ask()
            XCTAssertTrue(fixture.ai.questions.isEmpty)
            XCTAssertNil(fixture.assistant.answer)
        }
    }

    func testAQuestionIsAnsweredFromTheAnonymisedSummary() async throws {
        let fixture = try makeFixture(now: date(3, 6), transactions: [
            transaction("a:1", "Dishoom", 6_051, .eatingOut, date(2, 3)),
            transaction("a:2", "Tesco", 1_000, .groceries, date(3, 2)),
        ])
        fixture.assistant.question = "  How much on eating out last month?  "
        XCTAssertTrue(fixture.assistant.canAsk)

        await fixture.assistant.ask()

        XCTAssertEqual(fixture.ai.questions, ["How much on eating out last month?"])
        XCTAssertEqual(fixture.assistant.answer, "You spent £61 eating out.")
        XCTAssertEqual(fixture.assistant.askedQuestion, "How much on eating out last month?")
        XCTAssertEqual(fixture.assistant.question, "", "Ready for the next question")
        let summary = try XCTUnwrap(fixture.ai.summaries.first)
        XCTAssertEqual(summary.months.map(\.month), ["2024-02", "2024-03"])
        XCTAssertFalse(fixture.assistant.previewJSON().contains("Dishoom"), "No merchant names")

        fixture.assistant.question = String(repeating: "x", count: SpendingAILimits.maxQuestionLength + 1)
        XCTAssertFalse(fixture.assistant.canAsk)
    }

    func testSuggestedQuestionsComeFromTheUsersMonthsAndATapAsksWithAChart() async throws {
        let fixture = try makeFixture(now: date(3, 6), transactions: [
            transaction("a:1", "Dishoom", 6_051, .eatingOut, date(1, 3)),
            transaction("a:2", "Dishoom", 9_000, .eatingOut, date(2, 3)),
            transaction("a:3", "Tesco", 4_000, .groceries, date(2, 9)),
            transaction("a:4", "Tesco", 1_000, .groceries, date(3, 2)),
        ])
        fixture.assistant.reloadSuggestedQuestions()
        XCTAssertTrue(fixture.ai.questions.isEmpty, "Nothing is sent to suggest questions")
        XCTAssertEqual(fixture.assistant.suggestedQuestions.first, "What changed this month?")
        XCTAssertTrue(fixture.assistant.suggestedQuestions.contains("Where did my money go in February?"))
        XCTAssertTrue(fixture.assistant.suggestedQuestions.contains("How has Groceries changed lately?"), "Up £40 in February")

        fixture.ai.chartKind = "breakdown"
        await fixture.assistant.ask(suggested: "Where did my money go in February?")

        XCTAssertEqual(fixture.ai.questions, ["Where did my money go in February?"])
        XCTAssertEqual(fixture.assistant.askedQuestion, "Where did my money go in February?")
        let chart = try XCTUnwrap(fixture.assistant.answerChart)
        XCTAssertEqual(chart.kind, .breakdown)
        XCTAssertEqual(chart.bars.map(\.key), ["Eating out", "Groceries"])
        XCTAssertEqual(chart.bars.map(\.amountGBP), [90, 40], "From the summary that was sent")
        XCTAssertFalse(fixture.assistant.suggestedQuestions.contains("Where did my money go in February?"), "Not offered again straight away")

        fixture.ai.chartKind = nil
        await fixture.assistant.ask(suggested: "What changed this month?")
        XCTAssertNil(fixture.assistant.answerChart, "The last answer's chart doesn't linger")
    }

    func testChipsDoNothingWithoutAIAndFallBackToExamplesWithoutData() async throws {
        let fixture = try makeFixture(now: date(3, 6), aiOn: false)
        fixture.assistant.reloadSuggestedQuestions()
        XCTAssertEqual(fixture.assistant.suggestedQuestions, SpendingAssistant.exampleQuestions)
        await fixture.assistant.ask(suggested: SpendingAssistant.exampleQuestions[0])
        XCTAssertTrue(fixture.ai.questions.isEmpty)
        XCTAssertNil(fixture.assistant.answer)
    }

    func testFailuresAreShownAndNothingIsAnswered() async throws {
        let fixture = try makeFixture(now: date(3, 6))
        fixture.ai.failure = .dailyLimitReached("Limit of 20 reached.")
        fixture.assistant.question = "Anything?"
        await fixture.assistant.ask()
        XCTAssertNil(fixture.assistant.answer)
        XCTAssertEqual(fixture.assistant.error?.message, "Limit of 20 reached.")
        XCTAssertEqual(fixture.assistant.question, "Anything?", "Kept to try again")
    }

    func testLastMonthIsReviewedOnceAndTheReviewIsKept() async throws {
        let fixture = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 4_000, .groceries, date(2, 10))])
        XCTAssertEqual(fixture.assistant.reviewMonthKey, "2024-02")
        XCTAssertTrue(fixture.assistant.canWriteReview)

        await fixture.assistant.writeReview()

        XCTAssertEqual(fixture.ai.reviewedMonths, ["2024-02"])
        XCTAssertEqual(fixture.assistant.review?.headline, "A quiet month.")
        XCTAssertFalse(fixture.assistant.canWriteReview, "Once a month")
        let reopened = AppSettings(defaults: fixture.defaults)
        XCTAssertEqual(reopened.aiMonthlyReview?.month, "2024-02", "Kept on this iPhone")

        // In April, February's review is out of date and March has no spending to review.
        let april = SpendingAssistant(repository: fixture.repository, settings: fixture.settings, provider: fixture.ai,
                                      canUseAI: { true }, calendar: calendar, now: { self.date(4, 2) })
        XCTAssertNil(april.review)
        XCTAssertFalse(april.canWriteReview)
    }

    func testBudgetSuggestionsNeedAFinishedMonth() async throws {
        let empty = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 1_000, .groceries, date(3, 2))])
        XCTAssertFalse(empty.assistant.canSuggestBudgets)

        let fixture = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 30_000, .groceries, date(2, 10))])
        fixture.ai.budgets = [BudgetSuggestion(category: .groceries, amountMinor: 30_000, reason: "Usually £300.")]
        let suggestions = await fixture.assistant.suggestBudgets()
        XCTAssertEqual(suggestions.map(\.category), [.groceries])
        XCTAssertTrue(fixture.settings.categoryBudgets.isEmpty, "Nothing saved until the user saves")

        fixture.ai.budgets = []
        _ = await fixture.assistant.suggestBudgets()
        XCTAssertEqual(fixture.assistant.error?.title, "No budgets to suggest")
    }

    func testOnlyAutomaticOtherMerchantsAreSortedAndOnlyWhenApplied() async throws {
        let now = date(3, 6)
        let fixture = try makeFixture(now: now, transactions: [
            transaction("a:1", "PURE GYM", 2_000, .other, date(3, 1)),
            transaction("a:2", "PURE GYM", 2_000, .other, date(2, 1)),
            transaction("a:3", "Deliveroo", 1_500, .other, date(2, 20)),
            transaction("a:4", "Old Shop", 900, .other, date(1, 1).addingTimeInterval(-40 * 86_400)),
            transaction("a:5", "Tesco", 1_000, .groceries, date(3, 2)),
            transaction("a:6", "Mum", 5_000, .other, date(3, 3)),
        ])
        try fixture.repository.setUserCategory(.other, forTransactionIDs: ["a:6"])
        fixture.repository.markCloudSynced(ids: ["a:1", "a:2", "a:3", "a:4", "a:5", "a:6"], at: Date().addingTimeInterval(60))
        XCTAssertTrue(fixture.repository.cloudDirty().isEmpty)
        var changes = 0
        fixture.assistant.onTransactionsChanged = { changes += 1 }
        fixture.repository.rules = MerchantCategoryRules(settings: fixture.settings)

        fixture.assistant.reloadUnsortedMerchants()
        XCTAssertEqual(fixture.assistant.unsortedMerchants, ["PURE GYM", "Deliveroo"],
                       "Most frequent first; older than 90 days, other categories and the user's own Other left out")

        fixture.ai.categories = [CategorySuggestion(merchant: "PURE GYM", category: .health),
                                 CategorySuggestion(merchant: "Deliveroo", category: .eatingOut)]
        await fixture.assistant.suggestCategories()
        XCTAssertEqual(fixture.ai.merchantsAsked, [["PURE GYM", "Deliveroo"]])
        XCTAssertEqual(fixture.repository.transaction(id: "a:1")?.category, .other, "Nothing changes until applied")

        fixture.assistant.selectedMerchants.remove("Deliveroo")
        let changed = fixture.assistant.applySelectedCategories()

        XCTAssertEqual(changed, 2)
        XCTAssertEqual(fixture.repository.transaction(id: "a:1")?.userCategory, .health)
        XCTAssertEqual(fixture.repository.transaction(id: "a:2")?.userCategory, .health)
        XCTAssertEqual(fixture.repository.transaction(id: "a:3")?.category, .other, "Not selected")
        XCTAssertEqual(fixture.assistant.unsortedMerchants, ["Deliveroo"])
        XCTAssertEqual(fixture.assistant.categorySuggestions.map(\.merchant), ["Deliveroo"])
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(fixture.repository.rules?.category(for: "PURE GYM"), .health, "New PURE GYM transactions too")
        XCTAssertNil(fixture.repository.rules?.category(for: "Deliveroo"))
        XCTAssertEqual(Set(fixture.repository.cloudDirty().map(\.id)), ["a:1", "a:2"], "Synced like any edit")
    }

    func testResettingSettingsForgetsTheReview() {
        let settings = AppSettings(defaults: UserDefaults(suiteName: "assistant.\(UUID().uuidString)")!)
        settings.aiMonthlyReview = MonthlyReview(month: "2024-02", headline: "h", points: [])
        settings.resetToDefaults()
        XCTAssertNil(settings.aiMonthlyReview)
    }

    // MARK: Review written on the iPhone (task 42)

    func testWithoutTheCloudAIThisIPhoneWritesTheReviewAndNothingIsSent() async throws {
        @MainActor final class Asked { var calls: [(String, SpendingSummary)] = [] }
        let asked = Asked()
        let writer = OnDeviceReviewWriter(isAvailable: { true }, write: { month, summary in
            asked.calls.append((month, summary))
            return MonthlyReview(month: month, headline: "On device.", points: [], writtenOnDevice: true)
        })
        let fixture = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 4_000, .groceries, date(2, 10))],
                                      pro: false, onDevice: writer)
        XCTAssertFalse(fixture.assistant.isAvailable)
        XCTAssertTrue(fixture.assistant.canWriteReviewOnDevice)

        await fixture.assistant.writeReviewOnDevice()

        XCTAssertEqual(asked.calls.map(\.0), ["2024-02"])
        XCTAssertEqual(asked.calls.first?.1, fixture.assistant.summary(), "The same summary the cloud AI gets")
        XCTAssertTrue(fixture.ai.reviewedMonths.isEmpty, "Nothing sent")
        XCTAssertEqual(fixture.assistant.review?.writtenOnDevice, true)
        XCTAssertFalse(fixture.assistant.canWriteReviewOnDevice, "Once a month")
    }

    func testProWithAIOnKeepsTheCloudReview() throws {
        let writer = OnDeviceReviewWriter(isAvailable: { true }, write: { _, _ in nil })
        let fixture = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 4_000, .groceries, date(2, 10))],
                                      onDevice: writer)
        XCTAssertTrue(fixture.assistant.isAvailable)
        XCTAssertFalse(fixture.assistant.canWriteReviewOnDevice)
        XCTAssertTrue(fixture.assistant.canWriteReview)
    }

    func testNoOnDeviceReviewWithoutTheModelAndAFailureIsShown() async throws {
        let none = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 4_000, .groceries, date(2, 10))],
                                   pro: false)
        XCTAssertFalse(none.assistant.canWriteReviewOnDevice)

        let failing = OnDeviceReviewWriter(isAvailable: { true }, write: { _, _ in nil })
        let fixture = try makeFixture(now: date(3, 6), transactions: [transaction("a:1", "Tesco", 4_000, .groceries, date(2, 10))],
                                      pro: false, onDevice: failing)
        await fixture.assistant.writeReviewOnDevice()
        XCTAssertNil(fixture.assistant.review)
        XCTAssertNotNil(fixture.assistant.reviewError)
        XCTAssertTrue(fixture.assistant.canWriteReviewOnDevice, "Can try again")
    }
}
