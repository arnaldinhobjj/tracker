import Foundation
import SharedModels

/// The only spending data DayLedger AI ever sees (for questions, the monthly review and budget
/// suggestions). Built on the device to be minimal and anonymised:
/// - net spend per category per month, in whole pounds
/// - the user's monthly budgets
/// - never transactions, merchants, dates of payments, accounts, balances or income
/// The app shows this exact JSON ("Preview what would be sent") before anything is sent.
public struct SpendingSummary: Codable, Equatable, Sendable {
    public struct CategoryAmount: Codable, Equatable, Sendable {
        public var category: String
        public var amountGBP: Int
    }

    public struct Month: Codable, Equatable, Sendable {
        /// "YYYY-MM".
        public var month: String
        /// The current month, so far.
        public var isPartial: Bool
        public var totalGBP: Int
        public var categories: [CategoryAmount]
    }

    public struct Budget: Codable, Equatable, Sendable {
        public var category: String
        public var monthlyGBP: Int
    }

    public var today: String
    public var currency: String
    /// Oldest first, ending with the current month.
    public var months: [Month]
    public var budgets: [Budget]

    /// The finished months (the review and budget suggestions need at least one).
    public var finishedMonths: [Month] { months.filter { !$0.isPartial } }
}

public struct SpendingSummaryBuilder: Sendable {
    /// Finished months included before the current one.
    public var monthCount: Int
    public var calendar: Calendar

    public init(monthCount: Int = 12, calendar: Calendar = .current) {
        self.monthCount = monthCount
        self.calendar = calendar
    }

    /// `transactions` should cover at least `monthCount` months before `now`. Months before the
    /// first transaction are left out (they'd read as "spent nothing").
    public func build(transactions: [BankTransaction], budgets: [SpendCategory: Int], now: Date) -> SpendingSummary {
        let current = SpendingInsights.month(containing: now, calendar: calendar)
        var intervals = [current]
        while intervals.count < monthCount + 1 {
            intervals.insert(SpendingInsights.previousMonth(before: intervals[0], calendar: calendar), at: 0)
        }
        if let first = transactions.map(\.timestamp).min() {
            let firstMonth = SpendingInsights.month(containing: first, calendar: calendar).start
            intervals.removeAll { $0.start < firstMonth }
        } else {
            intervals = [current]
        }

        let months = intervals.map { interval -> SpendingSummary.Month in
            let inMonth = transactions.filter { $0.timestamp >= interval.start && $0.timestamp < interval.end }
            let categories = SpendingInsights.byCategory(inMonth)
                .map { SpendingSummary.CategoryAmount(category: $0.category.displayName, amountGBP: Self.pounds($0.amountMinor)) }
                .filter { $0.amountGBP > 0 }
            return SpendingSummary.Month(
                month: BudgetAlertPlanner.monthKey(for: interval.start, calendar: calendar),
                isPartial: interval == current,
                totalGBP: Self.pounds(max(0, SpendingCalculator.netSpendMinor(inMonth))),
                categories: categories
            )
        }
        let budgetList = budgets
            .filter { $0.value > 0 }
            .sorted { $0.key.rawValue < $1.key.rawValue }
            .map { SpendingSummary.Budget(category: $0.key.displayName, monthlyGBP: Self.pounds($0.value)) }

        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_GB_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        return SpendingSummary(today: dayFormatter.string(from: now), currency: "GBP", months: months, budgets: budgetList)
    }

    /// Whole pounds, rounded to the nearest.
    static func pounds(_ minor: Int) -> Int {
        Int((Double(minor) / 100).rounded())
    }
}

/// The category a name from the AI refers to: its display name ("Eating out") or raw value.
public func spendCategory(named name: String) -> SpendCategory? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return SpendCategory.allCases.first {
        $0.displayName.caseInsensitiveCompare(trimmed) == .orderedSame || $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame
    }
}

// MARK: - Answers

/// A month's review, kept on the device so it's only written once per month.
public struct MonthlyReview: Codable, Equatable, Sendable {
    public var month: String
    public var headline: String
    public var points: [String]
    /// True when Apple's on-device model wrote it (nil: the cloud AI, as in older saved reviews).
    public var writtenOnDevice: Bool?

    public init(month: String, headline: String, points: [String], writtenOnDevice: Bool? = nil) {
        self.month = month
        self.headline = headline
        self.points = points
        self.writtenOnDevice = writtenOnDevice
    }
}

public struct BudgetSuggestion: Equatable, Sendable, Identifiable {
    public var category: SpendCategory
    public var amountMinor: Int
    public var reason: String
    public var id: SpendCategory { category }

    public init(category: SpendCategory, amountMinor: Int, reason: String) {
        self.category = category
        self.amountMinor = amountMinor
        self.reason = reason
    }
}

public struct CategorySuggestion: Equatable, Sendable, Identifiable {
    public var merchant: String
    public var category: SpendCategory
    public var id: String { merchant }

    public init(merchant: String, category: SpendCategory) {
        self.merchant = merchant
        self.category = category
    }
}

/// Validates the model's answers. Like `ProposalParser`, everything is untrusted input: anything
/// out of range or unknown is dropped.
public enum SpendingAnswerParser {
    public static let maxAnswerLength = 1_500
    public static let maxBudgetGBP = 100_000
    /// Categories the AI may put an unsorted merchant in: the built-in spending ones, then the
    /// user's own (their names are sent with the merchants, so they can be chosen too), up to the
    /// backend's limits of 20 categories of at most 40 characters.
    public static var sortableCategories: [SpendCategory] {
        let builtIn = SpendCategory.builtIn.filter { $0 != .transfer && $0 != .income && $0 != .other }
        let custom = SpendCategory.allCases.filter { $0.isCustom && $0.displayName.count <= maxCategoryNameLength }
        return Array((builtIn + custom).prefix(maxSortableCategories))
    }

    public static let maxSortableCategories = 20
    public static let maxCategoryNameLength = 40

    private static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        guard let data = ProposalParser.extractJSON(from: text).data(using: .utf8),
              let value = try? JSONDecoder().decode(T.self, from: data) else {
            throw AIError.invalidResponse(String(localized: "The AI response wasn't valid JSON."))
        }
        return value
    }

    private static func clean(_ text: String?, max: Int) -> String? {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(max))
    }

    public static func answer(_ text: String) throws -> String {
        struct Payload: Decodable { let answer: String? }
        guard let answer = clean(try decode(Payload.self, from: text).answer, max: maxAnswerLength) else {
            throw AIError.invalidResponse(String(localized: "The AI didn't answer."))
        }
        return answer
    }

    public static func review(_ text: String, month: String) throws -> MonthlyReview {
        struct Payload: Decodable { let headline: String?; let points: [String]? }
        let payload = try decode(Payload.self, from: text)
        guard let headline = clean(payload.headline, max: 300) else {
            throw AIError.invalidResponse(String(localized: "The AI's review was empty."))
        }
        let points = (payload.points ?? []).compactMap { clean($0, max: 300) }.prefix(6)
        return MonthlyReview(month: month, headline: headline, points: Array(points))
    }

    public static func budgets(_ text: String) throws -> [BudgetSuggestion] {
        struct Payload: Decodable {
            struct Item: Decodable { let category: String?; let monthlyGBP: Int?; let reason: String? }
            let budgets: [Item]?
        }
        guard let items = try decode(Payload.self, from: text).budgets else {
            throw AIError.invalidResponse(String(localized: "The AI response had no budgets."))
        }
        var seen = Set<SpendCategory>()
        return items.compactMap { item -> BudgetSuggestion? in
            guard let category = item.category.flatMap(spendCategory(named:)),
                  BudgetCalculator.budgetableCategories.contains(category),
                  let pounds = item.monthlyGBP, (1...maxBudgetGBP).contains(pounds),
                  seen.insert(category).inserted else { return nil }
            return BudgetSuggestion(category: category, amountMinor: pounds * 100, reason: clean(item.reason, max: 200) ?? "")
        }
    }

    /// Only merchants that were asked about, each once, in a category they may be sorted into.
    public static func categories(_ text: String, merchants: [String]) throws -> [CategorySuggestion] {
        struct Payload: Decodable {
            struct Item: Decodable { let merchant: String?; let category: String? }
            let suggestions: [Item]?
        }
        guard let items = try decode(Payload.self, from: text).suggestions else {
            throw AIError.invalidResponse(String(localized: "The AI response had no suggestions."))
        }
        let asked = Set(merchants)
        var seen = Set<String>()
        return items.compactMap { item -> CategorySuggestion? in
            guard let merchant = item.merchant, asked.contains(merchant),
                  let category = item.category.flatMap(spendCategory(named:)),
                  sortableCategories.contains(category),
                  seen.insert(merchant).inserted else { return nil }
            return CategorySuggestion(merchant: merchant, category: category)
        }
    }
}

/// DayLedger AI for spending (DayLedger Pro).
public protocol SpendingAIProvider: Sendable {
    func answer(_ question: String, summary: SpendingSummary) async throws -> String
    /// The answer with the chart that fits it, if any (built on the device from `summary`).
    func chartedAnswer(_ question: String, summary: SpendingSummary) async throws -> ChartedSpendingAnswer
    func review(month: String, summary: SpendingSummary) async throws -> MonthlyReview
    func suggestBudgets(summary: SpendingSummary) async throws -> [BudgetSuggestion]
    func suggestCategories(for merchants: [String]) async throws -> [CategorySuggestion]
}

extension SpendingAIProvider {
    /// Providers that only answer in words: no chart.
    public func chartedAnswer(_ question: String, summary: SpendingSummary) async throws -> ChartedSpendingAnswer {
        ChartedSpendingAnswer(text: try await answer(question, summary: summary))
    }
}

/// Limits the backend applies too; checked first so the request isn't wasted.
public enum SpendingAILimits {
    public static let maxQuestionLength = 300
    public static let maxMerchants = 40
}
