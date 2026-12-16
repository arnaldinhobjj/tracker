import Foundation
import SharedModels
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Suggests a category for a payment with Apple's on-device model (iOS 26 and later, on iPhones
/// with Apple Intelligence turned on). Nothing leaves the iPhone and it's free, so it works
/// without Pro. Where the model isn't available it quietly suggests nothing.
public enum OnDeviceCategoriser {
    /// The categories a payment can be suggested into: the built-in spending categories and the
    /// user's own, not Transfer, Income or Other.
    public static var choices: [SpendCategory] {
        SpendCategory.allCases.filter { $0 != .transfer && $0 != .income && $0 != .other }
    }

    /// Whether the on-device model can be asked now.
    public static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// One category for the payment, or nil (model unavailable, unsure, or an answer that isn't
    /// one of `choices`).
    public static func suggestion(merchant: String, statement: String,
                                  choices: [SpendCategory] = OnDeviceCategoriser.choices) async -> SpendCategory? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability, !choices.isEmpty else { return nil }
            let session = LanguageModelSession(instructions: OnDeviceCategoryPrompt.instructions)
            do {
                let response = try await session.respond(
                    to: OnDeviceCategoryPrompt.prompt(merchant: merchant, statement: statement, choices: choices),
                    options: GenerationOptions(temperature: 0))
                return OnDeviceCategoryPrompt.category(from: response.content, among: choices)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

/// What the on-device model is asked, and how its answer is read. Its answer is untrusted text:
/// only an exact category name from the list counts.
public enum OnDeviceCategoryPrompt {
    public static let instructions = """
        You sort UK bank payments into spending categories. Answer with exactly one category name \
        from the list you are given, and nothing else. If you can't tell, answer "Unsure".
        """

    public static func prompt(merchant: String, statement: String, choices: [SpendCategory]) -> String {
        let merchant = String(merchant.prefix(80))
        let statement = String(statement.prefix(120))
        return """
            Categories: \(choices.map(\.displayName).joined(separator: ", "))
            Merchant: \(merchant)
            Statement text: \(statement)
            Category:
            """
    }

    /// The category the answer names: the whole answer (ignoring case, quotes and a full stop),
    /// or failing that the one category named in it. Nil for "Unsure", nothing, or more than one.
    public static func category(from answer: String, among choices: [SpendCategory]) -> SpendCategory? {
        let cleaned = answer.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'.*`")))
        if let exact = choices.first(where: { $0.displayName.caseInsensitiveCompare(cleaned) == .orderedSame }) {
            return exact
        }
        let named = choices.filter { answer.range(of: $0.displayName, options: [.caseInsensitive]) != nil }
        // "Eating out" also contains no other name; but "Shopping" inside "Grocery shopping" with
        // Groceries would be two: too unsure to suggest.
        let longest = named.max { $0.displayName.count < $1.displayName.count }
        guard let longest else { return nil }
        let others = named.filter { $0 != longest && longest.displayName.range(of: $0.displayName, options: .caseInsensitive) == nil }
        return others.isEmpty ? longest : nil
    }
}
