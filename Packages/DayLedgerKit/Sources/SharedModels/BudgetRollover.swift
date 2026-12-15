import Foundation

/// Rollover budgets: a budget with "Roll over" on carries last month's leftover into this month
/// (or, after an overspend, starts this month that much lower).
///
/// - Only one month deep: the carry is the set amount minus what was spent last month, so a
///   leftover doesn't keep growing month after month.
/// - A month's limit never goes below 0.
/// - With no transactions at all last month (a new user, say) nothing is carried, as an empty
///   month isn't a month of spending nothing.
///
/// Which budgets roll over is kept in the app's defaults (cleared by "Delete all my data"); the
/// app registers them once at launch with `register(defaults:)`.
public enum BudgetRollover {
    /// The raw values of the categories whose budget rolls over.
    public static let storageKey = "budgets.rolloverCategories"

    // MARK: The switch

    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var defaults: UserDefaults?
    }

    private static let store = Store()

    /// Where the switches are kept from now on. Called once at launch.
    public static func register(defaults: UserDefaults) {
        store.lock.withLock { store.defaults = defaults }
    }

    private static var defaults: UserDefaults? { store.lock.withLock { store.defaults } }

    /// The categories whose budget rolls over (none until `register(defaults:)` has run).
    public static var enabledCategories: Set<SpendCategory> {
        decode(defaults?.stringArray(forKey: storageKey) ?? [])
    }

    public static func isEnabled(for category: SpendCategory) -> Bool {
        enabledCategories.contains(category)
    }

    /// Turns rollover on or off for `category`'s budget (off by default).
    public static func setEnabled(_ enabled: Bool, for category: SpendCategory) {
        guard let defaults else { return }
        var categories = enabledCategories
        if enabled { categories.insert(category) } else { categories.remove(category) }
        defaults.set(encode(categories), forKey: storageKey)
    }

    /// Stored raw values → categories. Unknown values (a deleted category of the user's, or one
    /// written by a newer version) are dropped.
    public static func decode(_ stored: [String]) -> Set<SpendCategory> {
        Set(stored.compactMap { raw in
            SpendCategory(rawValue: raw).flatMap { $0.rawValue == raw ? $0 : nil }
        })
    }

    public static func encode(_ categories: Set<SpendCategory>) -> [String] {
        categories.map(\.rawValue).sorted()
    }

    // MARK: The carry

    /// What one budget carries into the next month: positive when there was some left, negative
    /// after an overspend. Refunds beyond the spending count as nothing spent.
    public static func carriedMinor(setMinor: Int, lastMonthSpentMinor: Int) -> Int {
        setMinor - max(0, lastMonthSpentMinor)
    }

    /// The carry into this month for each budget in `enabled`, from last month's transactions.
    /// Empty without any transaction last month. Categories with nothing to carry are left out.
    ///
    /// - Parameter lastMonth: The previous month's transactions (all of them, not only the
    ///   budgeted categories').
    public static func carries(budgets: [SpendCategory: Int], enabled: Set<SpendCategory>,
                               lastMonth: [BankTransaction]) -> [SpendCategory: Int] {
        guard !enabled.isEmpty, !lastMonth.isEmpty else { return [:] }
        let spent = Dictionary(SpendingInsights.byCategory(lastMonth).map { ($0.category, $0.amountMinor) },
                               uniquingKeysWith: +)
        var carries: [SpendCategory: Int] = [:]
        for (category, setMinor) in budgets where setMinor > 0 && enabled.contains(category) {
            let carry = carriedMinor(setMinor: setMinor, lastMonthSpentMinor: spent[category] ?? 0)
            if carry != 0 { carries[category] = carry }
        }
        return carries
    }

    /// The carry into `month` for the budgets the user rolls over, reading the month before it
    /// through `transactions`.
    public static func carries(budgets: [SpendCategory: Int], into month: DateInterval, calendar: Calendar = .current,
                               transactions: (_ start: Date, _ end: Date) -> [BankTransaction]) -> [SpendCategory: Int] {
        let enabled = enabledCategories.intersection(budgets.keys)
        guard !enabled.isEmpty else { return [:] }
        let previous = SpendingInsights.previousMonth(before: month, calendar: calendar)
        return carries(budgets: budgets, enabled: enabled, lastMonth: transactions(previous.start, previous.end))
    }

    /// A month's limit: the set amount plus the carry, never below 0.
    public static func limitMinor(setMinor: Int, carriedMinor: Int) -> Int {
        max(0, setMinor + carriedMinor)
    }
}
