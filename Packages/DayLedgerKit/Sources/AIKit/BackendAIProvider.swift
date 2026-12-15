import Foundation
import Networking
import SharedModels

/// DayLedger Pro's AI suggestions, through the `ai-suggest` Edge Function. The function holds
/// DayLedger's Anthropic key, builds the prompt and enforces a daily limit; the app sends only
/// the anonymised `RoutineSummary` (the same JSON "Preview what would be sent" shows) and
/// validates every proposal that comes back with `ProposalParser`.
public struct BackendAIProvider: AIProvider {
    public let id = "dayledger"
    public let displayName = "DayLedger AI (Claude)"
    /// How long the app waits for the function. Longer than its own 110-second wait for the
    /// model, so a slow answer that the server does return (and counts against the daily limit)
    /// still reaches the app.
    public static let requestTimeout: TimeInterval = 120

    /// POSTs a JSON body to the function as the signed-in user and returns the response body.
    private let send: @Sendable (Data) async throws -> Data

    public init(send: @escaping @Sendable (Data) async throws -> Data) {
        self.send = send
    }

    struct Response: Decodable {
        let text: String
    }

    public func proposeEvents(for summary: RoutineSummary, parser: ProposalParser) async throws -> ProposalParseResult {
        try parser.parse(try await request(["summary": summary]))
    }

    /// Sends a request body and returns the model's JSON text.
    private func request(_ body: some Encodable) async throws -> String {
        let encoded = try JSONEncoder().encode(body)
        let data: Data
        do {
            data = try await send(encoded)
        } catch let error as NetworkError {
            throw Self.map(error)
        }
        guard let response = try? JSONDecoder().decode(Response.self, from: data) else {
            throw AIError.invalidResponse(String(localized: "Unexpected response from DayLedger's AI service."))
        }
        return response.text
    }

    /// Error bodies are `{"error": "<code>", "message": "<text>"}`.
    static func map(_ error: NetworkError) -> AIError {
        struct Body: Decodable {
            let error: String?
            let message: String?
        }
        let body = error.body.flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(Body.self, from: $0) }
        switch (error.statusCode, body?.error) {
        case (403?, "not_entitled"?): return .notEntitled
        case (429?, _): return .dailyLimitReached(body?.message ?? String(localized: "You've reached today's limit. Try again tomorrow."))
        case (422?, "refused"?): return .refused
        case (502?, "truncated"?): return .truncated
        case (503?, _): return .overloaded
        case (let status?, _) where status >= 400:
            return .providerError(status: status, message: body?.message ?? String(localized: "Error \(status)"))
        default:
            switch error {
            case .offline: return .offline
            default: return .network(String(describing: error))
            }
        }
    }
}

// MARK: - Spending

extension BackendAIProvider: SpendingAIProvider {
    struct SummaryRequest: Encodable {
        let kind: String
        let summary: SpendingSummary
        var question: String?
        var month: String?
    }

    struct CategoriesRequest: Encodable {
        let kind = "categories"
        let merchants: [String]
        let categories: [String]
    }

    public func answer(_ question: String, summary: SpendingSummary) async throws -> String {
        try await chartedAnswer(question, summary: summary).text
    }

    public func chartedAnswer(_ question: String, summary: SpendingSummary) async throws -> ChartedSpendingAnswer {
        let question = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(SpendingAILimits.maxQuestionLength))
        let text = try await request(SummaryRequest(kind: "question", summary: summary, question: question))
        return try SpendingAnswerParser.chartedAnswer(text, summary: summary)
    }

    public func review(month: String, summary: SpendingSummary) async throws -> MonthlyReview {
        try SpendingAnswerParser.review(try await request(SummaryRequest(kind: "monthlyReview", summary: summary, month: month)), month: month)
    }

    public func suggestBudgets(summary: SpendingSummary) async throws -> [BudgetSuggestion] {
        try SpendingAnswerParser.budgets(try await request(SummaryRequest(kind: "budgets", summary: summary)))
    }

    public func suggestCategories(for merchants: [String]) async throws -> [CategorySuggestion] {
        let merchants = Array(merchants.prefix(SpendingAILimits.maxMerchants))
        guard !merchants.isEmpty else { return [] }
        let categories = SpendingAnswerParser.sortableCategories.map(\.displayName)
        let text = try await request(CategoriesRequest(merchants: merchants, categories: categories))
        return try SpendingAnswerParser.categories(text, merchants: merchants)
    }
}
