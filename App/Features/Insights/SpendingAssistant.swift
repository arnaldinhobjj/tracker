import AIKit
import Foundation
import Observation
import SharedModels

/// DayLedger AI for spending (DayLedger Pro, and only when AI is turned on in Settings):
/// questions about your spending, a review of last month, budget suggestions, and categories for
/// merchants DayLedger couldn't sort. Only the anonymised `SpendingSummary` is sent (or, for
/// categories, just the merchant names shown on screen); every answer is checked on the device.
@MainActor
@Observable
final class SpendingAssistant {
    var question = ""
    private(set) var askedQuestion: String?
    private(set) var answer: String?
    /// The chart that goes with the answer, drawn from the same summary (nil when none fits).
    private(set) var answerChart: SpendingAnswerChart?
    /// Chips under the question box: questions this user's own months can answer.
    private(set) var suggestedQuestions: [String] = []
    private(set) var isAsking = false

    private(set) var isWritingReview = false
    /// Shown in the review's place (the Insights list has no alert of its own).
    private(set) var reviewError: UserFacingError?
    private(set) var isSuggestingBudgets = false

    /// Merchants in "Other" (not chosen by the user) from the last 90 days, most frequent first.
    private(set) var unsortedMerchants: [String] = []
    private(set) var categorySuggestions: [CategorySuggestion] = []
    /// Suggestions the user wants applied (all of them to start with).
    var selectedMerchants: Set<String> = []
    private(set) var isSuggestingCategories = false
    private(set) var hasSuggestedCategories = false

    var error: UserFacingError?

    static let historyDays = 400
    static let unsortedDays = 90

    private let repository: TransactionRepository
    let settings: AppSettings
    private let provider: SpendingAIProvider?
    private let canUseAI: @MainActor () -> Bool
    /// Called after transactions are recategorised (refresh other screens and sync).
    @ObservationIgnored var onTransactionsChanged: @MainActor () -> Void = {}
    private let builder: SpendingSummaryBuilder
    private let calendar: Calendar
    private let now: () -> Date
    private let onDevice: OnDeviceReviewWriter

    init(repository: TransactionRepository, settings: AppSettings, provider: SpendingAIProvider?,
         canUseAI: @escaping @MainActor () -> Bool,
         calendar: Calendar = .current, now: @escaping () -> Date = Date.init,
         onDevice: OnDeviceReviewWriter = .apple) {
        self.onDevice = onDevice
        self.repository = repository
        self.settings = settings
        self.provider = provider
        self.canUseAI = canUseAI
        self.calendar = calendar
        self.now = now
        builder = SpendingSummaryBuilder(calendar: calendar)
    }

    /// AI is turned on, this account has Pro, and the build has the backend.
    var isAvailable: Bool { provider != nil && settings.aiAssistantEnabled && canUseAI() }

    /// Exactly what's sent with a question, the review or budget suggestions.
    func summary() -> SpendingSummary {
        let date = now()
        let start = calendar.date(byAdding: .day, value: -Self.historyDays, to: date) ?? date
        return builder.build(transactions: repository.transactions(from: start, to: date),
                             budgets: settings.categoryBudgets, now: date)
    }

    func previewJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(summary())).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    // MARK: Questions

    /// Offered when there isn't enough spending yet to suggest anything more specific.
    static let exampleQuestions = [
        String(localized: "How much did I spend eating out last month?"),
        String(localized: "Which category has gone up the most?"),
        String(localized: "Am I on track with my budgets this month?"),
    ]

    var canAsk: Bool {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.count <= SpendingAILimits.maxQuestionLength && !isAsking
    }

    func ask() async {
        guard canAsk, isAvailable, let provider else { return }
        let asked = question.trimmingCharacters(in: .whitespacesAndNewlines)
        isAsking = true
        defer { isAsking = false }
        error = nil
        do {
            let result = try await provider.chartedAnswer(asked, summary: summary())
            answer = result.text
            answerChart = result.chart
            askedQuestion = asked
            question = ""
            reloadSuggestedQuestions()
        } catch {
            self.error = UserFacingError(error)
        }
    }

    /// A tapped chip: asked straight away (with the same rules as a typed question).
    func ask(suggested: String) async {
        guard !isAsking else { return }
        question = suggested
        await ask()
    }

    /// Worked out on the device from the summary; nothing is sent until a chip is tapped.
    /// The question just answered isn't offered again.
    func reloadSuggestedQuestions() {
        let suggested = SuggestedQuestions.make(from: summary()).map(text(for:))
        suggestedQuestions = (suggested.isEmpty ? Self.exampleQuestions : suggested).filter { $0 != askedQuestion }
    }

    func text(for suggestion: SuggestedQuestion) -> String {
        switch suggestion {
        case .whatChangedThisMonth:
            String(localized: "What changed this month?")
        case .whereDidMoneyGo(let month):
            String(localized: "Where did my money go in \(monthName(month))?")
        case .categoryTrend(let category):
            String(localized: "How has \(category) changed lately?")
        case .budgetsOnTrack:
            String(localized: "Am I on track with my budgets this month?")
        case .comparedWithUsual:
            String(localized: "Is this month higher than usual?")
        }
    }

    /// "2024-02" → "February" (or the key itself if it isn't a month).
    func monthName(_ key: String, style: Date.FormatStyle.Symbol.Month = .wide) -> String {
        monthStart(key)?.formatted(.dateTime.month(style)) ?? key
    }

    func monthStart(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: 1, hour: 12))
    }

    // MARK: Monthly review

    /// "YYYY-MM" of last month, the one the review is about.
    var reviewMonthKey: String {
        let current = SpendingInsights.month(containing: now(), calendar: calendar)
        return BudgetAlertPlanner.monthKey(for: SpendingInsights.previousMonth(before: current, calendar: calendar).start, calendar: calendar)
    }

    /// Last month's name, e.g. "November".
    var reviewMonthName: String {
        let current = SpendingInsights.month(containing: now(), calendar: calendar)
        let previous = SpendingInsights.previousMonth(before: current, calendar: calendar).start
        return previous.formatted(.dateTime.month(.wide))
    }

    /// The saved review, if it's about last month.
    var review: MonthlyReview? {
        settings.aiMonthlyReview?.month == reviewMonthKey ? settings.aiMonthlyReview : nil
    }

    /// Last month had spending and hasn't been reviewed yet.
    var canWriteReview: Bool {
        review == nil && !isWritingReview && summary().months.contains { $0.month == reviewMonthKey && $0.totalGBP > 0 }
    }

    func writeReview() async {
        guard canWriteReview, isAvailable, let provider else { return }
        isWritingReview = true
        defer { isWritingReview = false }
        reviewError = nil
        do {
            settings.aiMonthlyReview = try await provider.review(month: reviewMonthKey, summary: summary())
        } catch {
            reviewError = UserFacingError(error)
        }
    }

    /// Without the cloud AI (no Pro, or DayLedger AI turned off), an iPhone with Apple
    /// Intelligence writes last month's review itself: free, and nothing is sent. Pro with AI on
    /// keeps the cloud review.
    var canWriteReviewOnDevice: Bool {
        !isAvailable && onDevice.isAvailable() && canWriteReview
    }

    func writeReviewOnDevice() async {
        guard canWriteReviewOnDevice else { return }
        isWritingReview = true
        defer { isWritingReview = false }
        reviewError = nil
        if let review = await onDevice.write(reviewMonthKey, summary()) {
            settings.aiMonthlyReview = review
        } else {
            reviewError = UserFacingError(title: String(localized: "Couldn't write the review"),
                                          message: String(localized: "This iPhone couldn't write it just now. Try again later."),
                                          action: .none)
        }
    }

    // MARK: Budgets

    /// Budget suggestions need at least one finished month.
    var canSuggestBudgets: Bool { isAvailable && !isSuggestingBudgets && !summary().finishedMonths.isEmpty }

    /// Suggested budgets, for the editor to fill in (nothing is saved until the user saves).
    func suggestBudgets() async -> [BudgetSuggestion] {
        guard canSuggestBudgets, let provider else { return [] }
        isSuggestingBudgets = true
        defer { isSuggestingBudgets = false }
        error = nil
        do {
            let suggestions = try await provider.suggestBudgets(summary: summary())
            if suggestions.isEmpty {
                error = UserFacingError(title: String(localized: "No budgets to suggest"),
                                        message: String(localized: "There isn't enough regular spending yet. Try again after another month."))
            }
            return suggestions
        } catch {
            self.error = UserFacingError(error)
            return []
        }
    }

    // MARK: Categories

    func reloadUnsortedMerchants() {
        let date = now()
        let start = calendar.date(byAdding: .day, value: -Self.unsortedDays, to: date) ?? date
        var counts: [String: Int] = [:]
        for transaction in repository.transactions(from: start, to: date) where Self.isUnsorted(transaction) {
            counts[transaction.merchant, default: 0] += 1
        }
        unsortedMerchants = counts
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(SpendingAILimits.maxMerchants)
            .map(\.key)
    }

    /// Spending DayLedger put in Other by itself (the user's own choice of Other is kept).
    static func isUnsorted(_ transaction: BankTransaction) -> Bool {
        transaction.category == .other && transaction.userCategory == nil && transaction.direction == .debit
            && !transaction.merchant.trimmingCharacters(in: .whitespaces).isEmpty
    }

    func suggestCategories() async {
        guard isAvailable, let provider, !unsortedMerchants.isEmpty, !isSuggestingCategories else { return }
        isSuggestingCategories = true
        defer { isSuggestingCategories = false }
        error = nil
        do {
            categorySuggestions = try await provider.suggestCategories(for: unsortedMerchants)
            selectedMerchants = Set(categorySuggestions.map(\.merchant))
            hasSuggestedCategories = true
        } catch {
            self.error = UserFacingError(error)
        }
    }

    /// Applies the selected suggestions to every unsorted transaction from those merchants, as if
    /// the user had chosen the category (kept when the bank refreshes, synced like any edit).
    /// Returns how many transactions changed.
    @discardableResult
    func applySelectedCategories() -> Int {
        let chosen = categorySuggestions.filter { selectedMerchants.contains($0.merchant) }
        guard !chosen.isEmpty else { return 0 }
        let date = now()
        let start = calendar.date(byAdding: .day, value: -Self.historyDays, to: date) ?? date
        let unsorted = repository.transactions(from: start, to: date).filter(Self.isUnsorted)
        var changed = 0
        do {
            for suggestion in chosen {
                let ids = unsorted.filter { $0.merchant == suggestion.merchant }.map(\.id)
                try repository.setUserCategory(suggestion.category, forTransactionIDs: ids, now: date)
                repository.rules?.set(suggestion.category, for: suggestion.merchant)
                changed += ids.count
            }
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't change the categories"),
                                         message: error.localizedDescription, action: .none)
        }
        let applied = Set(chosen.map(\.merchant))
        categorySuggestions.removeAll { applied.contains($0.merchant) }
        selectedMerchants.subtract(applied)
        reloadUnsortedMerchants()
        if changed > 0 { onTransactionsChanged() }
        return changed
    }
}

/// Apple's on-device model, as the assistant uses it (replaced in tests).
struct OnDeviceReviewWriter {
    var isAvailable: @MainActor () -> Bool
    var write: @MainActor (_ month: String, _ summary: SpendingSummary) async -> MonthlyReview?

    static var apple: OnDeviceReviewWriter { OnDeviceReviewWriter(
        isAvailable: { OnDeviceSummary.isAvailable },
        write: { month, summary in await OnDeviceSummary.review(month: month, summary: summary) }) }

    static var unavailable: OnDeviceReviewWriter { OnDeviceReviewWriter(isAvailable: { false }, write: { _, _ in nil }) }
}
