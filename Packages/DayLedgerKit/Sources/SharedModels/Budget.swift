import Foundation

/// How a category is doing against its monthly budget.
public struct BudgetStatus: Hashable, Sendable, Identifiable {
    public enum Level: Sendable, Hashable {
        /// Below 80% of the budget.
        case onTrack
        /// 80% or more, not over.
        case nearLimit
        case over
    }

    public var category: SpendCategory
    public var limitMinor: Int
    public var spentMinor: Int

    public var id: SpendCategory { category }

    public init(category: SpendCategory, limitMinor: Int, spentMinor: Int) {
        self.category = category
        self.limitMinor = limitMinor
        self.spentMinor = spentMinor
    }

    /// Spent as a share of the budget (0 when nothing is spent; above 1 when over).
    public var fraction: Double {
        limitMinor > 0 ? Double(max(0, spentMinor)) / Double(limitMinor) : 0
    }

    /// Left to spend; negative when over.
    public var remainingMinor: Int { limitMinor - spentMinor }

    public var level: Level {
        if spentMinor > limitMinor { return .over }
        if fraction >= BudgetCalculator.nearLimitFraction { return .nearLimit }
        return .onTrack
    }
}

public enum BudgetCalculator {
    /// From this share of a budget on, the category is shown as close to its limit.
    public static let nearLimitFraction = 0.8

    /// Categories a budget can be set for: the ones that count as spending.
    public static let budgetableCategories: [SpendCategory] = SpendCategory.allCases.filter { $0 != .transfer && $0 != .income }

    /// A status for every category with a budget (positive limit), most used first.
    public static func statuses(budgets: [SpendCategory: Int], spending: [CategorySpend]) -> [BudgetStatus] {
        let spent = Dictionary(spending.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        return budgets
            .filter { $0.value > 0 && budgetableCategories.contains($0.key) }
            .map { BudgetStatus(category: $0.key, limitMinor: $0.value, spentMinor: spent[$0.key] ?? 0) }
            .sorted { $0.fraction != $1.fraction ? $0.fraction > $1.fraction : $0.category.rawValue < $1.category.rawValue }
    }

    /// Budgets as stored (category raw value → minor units). Unknown categories and non-positive
    /// amounts are dropped, so a value written by a newer app version can't break this one.
    public static func decode(_ stored: [String: Int]) -> [SpendCategory: Int] {
        var budgets: [SpendCategory: Int] = [:]
        for (raw, amount) in stored {
            guard amount > 0, let category = SpendCategory(rawValue: raw), budgetableCategories.contains(category) else { continue }
            budgets[category] = amount
        }
        return budgets
    }

    public static func encode(_ budgets: [SpendCategory: Int]) -> [String: Int] {
        var stored: [String: Int] = [:]
        for (category, amount) in budgets where amount > 0 && budgetableCategories.contains(category) {
            stored[category.rawValue] = amount
        }
        return stored
    }

    /// Parses an amount typed by the user ("150", "£150", "12.50") into minor units. Nil when it
    /// isn't a positive amount.
    public static func minorUnits(fromTyped text: String) -> Int? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespaces)
        // The decimal pad types "12,50" where the decimal separator is a comma: a comma followed
        // by one or two digits (and no point) is the decimal separator; other commas group thousands.
        if !cleaned.contains("."), let comma = cleaned.lastIndex(of: ","),
           (1...2).contains(cleaned.distance(from: cleaned.index(after: comma), to: cleaned.endIndex)) {
            cleaned.replaceSubrange(comma...comma, with: ".")
        }
        cleaned = cleaned.replacingOccurrences(of: ",", with: "")
        // Digits with at most one decimal point and two decimals (Decimal(string:) would read
        // "12abc" as 12).
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard !cleaned.isEmpty, parts.count <= 2, parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              !parts[0].isEmpty, parts.count == 1 || (1...2).contains(parts[1].count) else { return nil }
        guard let value = Decimal(string: cleaned, locale: Locale(identifier: "en_GB")), value > 0 else { return nil }
        var scaled = value * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        let minor = NSDecimalNumber(decimal: rounded).intValue
        return minor > 0 ? minor : nil
    }
}

/// A budget notification: a category reached 80% of its budget, or went over.
public struct BudgetAlert: Hashable, Sendable {
    public var status: BudgetStatus
    /// `.nearLimit` or `.over`.
    public var level: BudgetStatus.Level

    public init(status: BudgetStatus, level: BudgetStatus.Level) {
        self.status = status
        self.level = level
    }
}

/// Which budget alerts to send now: each category alerts at most once per level per month, and
/// a category that went straight past its budget only gets the "over" alert.
public enum BudgetAlertPlanner {
    /// "2024-07", identifying the month the alerts belong to.
    public static func monthKey(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", components.year ?? 0, components.month ?? 0)
    }

    /// The record kept for an alert that was sent, e.g. "2024-07|eatingOut|over".
    public static func key(_ category: SpendCategory, _ level: BudgetStatus.Level, month: String) -> String {
        let name: String
        switch level {
        case .onTrack: name = "onTrack"
        case .nearLimit: name = "nearLimit"
        case .over: name = "over"
        }
        return "\(month)|\(category.rawValue)|\(name)"
    }

    /// Alerts not yet sent this month, in the order of `statuses`.
    public static func due(statuses: [BudgetStatus], alreadySent: Set<String>, month: String) -> [BudgetAlert] {
        statuses.compactMap { status in
            switch status.level {
            case .onTrack:
                return nil
            case .nearLimit:
                guard !alreadySent.contains(key(status.category, .nearLimit, month: month)),
                      !alreadySent.contains(key(status.category, .over, month: month)) else { return nil }
                return BudgetAlert(status: status, level: .nearLimit)
            case .over:
                guard !alreadySent.contains(key(status.category, .over, month: month)) else { return nil }
                return BudgetAlert(status: status, level: .over)
            }
        }
    }
}
