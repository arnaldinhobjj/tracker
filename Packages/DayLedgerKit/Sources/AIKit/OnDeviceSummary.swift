import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Writes the "Review of last month" with Apple's on-device model (iOS 26 and later, on iPhones
/// with Apple Intelligence turned on), from the same monthly summary the cloud AI gets. Nothing
/// leaves the iPhone and it's free for everyone. Where the model isn't available it writes nothing.
public enum OnDeviceSummary {
    /// Whether the on-device model can be asked now.
    public static var isAvailable: Bool { OnDeviceCategoriser.isAvailable }

    /// Last month's review, or nil (model unavailable, nothing usable in its answer).
    public static func review(month: String, summary: SpendingSummary) async -> MonthlyReview? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability,
                  let prompt = OnDeviceSummaryPrompt.prompt(month: month, summary: summary) else { return nil }
            let session = LanguageModelSession(instructions: OnDeviceSummaryPrompt.instructions)
            do {
                let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.3))
                return OnDeviceSummaryPrompt.review(from: response.content, month: month)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

/// What the on-device model is asked for the monthly review, and how its answer is read. The
/// answer is untrusted text, read like the cloud AI's.
public enum OnDeviceSummaryPrompt {
    public static let instructions = """
        You write a short, friendly review of one month of someone's spending in the UK, in pounds. \
        Use only the figures you are given and never invent any. Answer with JSON only: \
        {"headline": "one sentence", "points": ["up to four short sentences"]}.
        """

    /// The month's figures, the month before for comparison and the budgets, as JSON. Nil when
    /// the summary has no such month.
    public static func prompt(month: String, summary: SpendingSummary) -> String? {
        guard let index = summary.months.firstIndex(where: { $0.month == month }) else { return nil }
        var trimmed = summary
        let start = max(summary.months.startIndex, index - 1)
        trimmed.months = Array(summary.months[start...index])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(trimmed), let json = String(data: data, encoding: .utf8) else { return nil }
        return """
            Review the month \(month). Its figures, and the month before it for comparison:
            \(json)
            """
    }

    /// The review in the answer, marked as written on this iPhone; nil when there isn't one.
    public static func review(from answer: String, month: String) -> MonthlyReview? {
        guard var review = try? SpendingAnswerParser.review(answer, month: month) else { return nil }
        review.points = Array(review.points.prefix(4))
        review.writtenOnDevice = true
        return review
    }
}
