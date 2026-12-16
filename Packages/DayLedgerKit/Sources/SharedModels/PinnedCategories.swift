import Foundation

/// The categories pinned on Today (up to `maximum`), each shown as a slim bar of this month's
/// spending against its budget (with rollover), or against last month's spending without one.
/// Stored on this device in the app's defaults.
public enum PinnedCategories {
    public static let storageKey = "today.pinnedCategories"
    public static let maximum = 3

    /// The pinned categories, in the order they were pinned. A deleted custom category, which now
    /// reads as Other, is dropped (unless Other itself was pinned).
    public static func load(from defaults: UserDefaults) -> [SpendCategory] {
        let raw = defaults.stringArray(forKey: storageKey) ?? []
        var result: [SpendCategory] = []
        for value in raw {
            guard let category = SpendCategory(rawValue: value), category.rawValue == value,
                  !result.contains(category) else { continue }
            result.append(category)
        }
        return Array(result.prefix(maximum))
    }

    public static func save(_ categories: [SpendCategory], to defaults: UserDefaults) {
        var unique: [SpendCategory] = []
        for category in categories where !unique.contains(category) { unique.append(category) }
        defaults.set(unique.prefix(maximum).map(\.rawValue), forKey: storageKey)
    }

    /// Pins or unpins `category`. Pinning a fourth does nothing (returns false).
    @discardableResult
    public static func toggle(_ category: SpendCategory, in pinned: inout [SpendCategory]) -> Bool {
        if let index = pinned.firstIndex(of: category) {
            pinned.remove(at: index)
            return true
        }
        guard pinned.count < maximum else { return false }
        pinned.append(category)
        return true
    }

    /// One pinned category's bar.
    public struct Bar: Equatable, Sendable, Identifiable {
        public var category: SpendCategory
        public var spentMinor: Int
        /// The budget (with rollover), or last month's spending. 0: nothing to compare with.
        public var comparedMinor: Int
        /// True when `comparedMinor` is a budget, false when it's last month.
        public var isBudget: Bool

        public var id: SpendCategory { category }

        public init(category: SpendCategory, spentMinor: Int, comparedMinor: Int, isBudget: Bool) {
            self.category = category
            self.spentMinor = spentMinor
            self.comparedMinor = comparedMinor
            self.isBudget = isBudget
        }

        /// How full the bar is, 0 to 1 (a full bar once over).
        public var fraction: Double {
            guard comparedMinor > 0 else { return spentMinor > 0 ? 1 : 0 }
            return min(1, Double(max(0, spentMinor)) / Double(comparedMinor))
        }

        public var isOver: Bool { comparedMinor > 0 && spentMinor > comparedMinor }
    }

    /// The bars for `pinned`, from this month's budget statuses and spending by category.
    public static func bars(pinned: [SpendCategory], statuses: [BudgetStatus], thisMonth: [CategorySpend],
                            lastMonth: [CategorySpend]) -> [Bar] {
        let budgets = Dictionary(statuses.map { ($0.category, $0) }, uniquingKeysWith: { first, _ in first })
        let spent = Dictionary(thisMonth.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        let last = Dictionary(lastMonth.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        return pinned.map { category in
            if let status = budgets[category], status.limitMinor > 0 {
                return Bar(category: category, spentMinor: status.spentMinor, comparedMinor: status.limitMinor, isBudget: true)
            }
            return Bar(category: category, spentMinor: spent[category] ?? 0, comparedMinor: last[category] ?? 0, isBudget: false)
        }
    }
}
