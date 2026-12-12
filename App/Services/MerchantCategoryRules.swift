import Foundation
import Observation
import SharedModels

/// "Always put this merchant in this category": made when the user changes the category of all of
/// a merchant's transactions (or applies a DayLedger AI suggestion), so new transactions from that
/// merchant get the same category automatically. Kept on this iPhone with the other preferences.
struct MerchantCategoryRule: Codable, Hashable, Identifiable, Sendable {
    /// The merchant as the bank names it (shown in Settings).
    var merchant: String
    var category: SpendCategory

    var id: String { Self.key(for: merchant) }

    /// "Pure Gym" and " pure  gym" are the same merchant.
    static func key(for merchant: String) -> String {
        merchant.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

@MainActor
@Observable
final class MerchantCategoryRules {
    private let settings: AppSettings
    /// The payments, so deleting one of the user's own categories can move its payments to Other.
    /// Set when the app starts (`AppEnvironment`).
    @ObservationIgnored weak var repository: TransactionRepository?

    init(settings: AppSettings) {
        self.settings = settings
    }

    /// Alphabetical by merchant.
    var all: [MerchantCategoryRule] {
        settings.merchantCategoryRules.sorted { $0.merchant.localizedCaseInsensitiveCompare($1.merchant) == .orderedAscending }
    }

    func category(for merchant: String) -> SpendCategory? {
        let key = MerchantCategoryRule.key(for: merchant)
        guard !key.isEmpty else { return nil }
        return settings.merchantCategoryRules.first { $0.id == key }?.category
    }

    /// Sets the rule for this merchant, or with nil removes it.
    func set(_ category: SpendCategory?, for merchant: String) {
        let key = MerchantCategoryRule.key(for: merchant)
        guard !key.isEmpty else { return }
        var rules = settings.merchantCategoryRules.filter { $0.id != key }
        if let category {
            rules.append(MerchantCategoryRule(merchant: merchant.trimmingCharacters(in: .whitespaces), category: category))
        }
        settings.merchantCategoryRules = rules
    }

    func remove(_ rule: MerchantCategoryRule) {
        settings.merchantCategoryRules.removeAll { $0.id == rule.id }
    }

    /// How many merchants are always put in `category`.
    func count(for category: SpendCategory) -> Int {
        settings.merchantCategoryRules.filter { $0.category == category }.count
    }

    /// Removes the rules that put merchants in `category`: called before one of the user's own
    /// categories is deleted, so new payments from those merchants get an automatic category
    /// rather than Other.
    func removeRules(for category: SpendCategory) {
        settings.merchantCategoryRules.removeAll { $0.category == category }
    }

    /// Deletes one of the user's own categories: its payments are stored as Other (the user's
    /// choice, so a bank refresh keeps them there, and synced like any edit), its rules are
    /// removed, and it leaves the list (so its budget reads as gone).
    func deleteCustomCategory(_ custom: CustomCategory) {
        if let repository {
            let ids = repository.history(category: custom.category, limit: 1_000_000).map(\.id)
            try? repository.setUserCategory(.other, forTransactionIDs: ids)
        }
        removeRules(for: custom.category)
        CustomCategories.replace(with: CustomCategories.deleting(custom.id, from: CustomCategories.all))
    }
}
