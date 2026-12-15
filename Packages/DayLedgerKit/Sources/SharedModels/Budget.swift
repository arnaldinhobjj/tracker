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
    /// This month's limit: the set amount, plus what rolled over from last month (`BudgetRollover`).
    public var limitMinor: Int
    public var spentMinor: Int
    /// How much of `limitMinor` came from last month: positive for a leftover, negative after an
    /// overspend, 0 without rollover.
    public var rolledOverMinor: Int

    public var id: SpendCategory { category }

    public init(category: SpendCategory, limitMinor: Int, spentMinor: Int, rolledOverMinor: Int = 0) {
        self.category = category
        self.limitMinor = limitMinor
        self.spentMinor = spentMinor
        self.rolledOverMinor = rolledOverMinor
    }

    /// The amount the user set, before any rollover.
    public var setMinor: Int { limitMinor - rolledOverMinor }

    /// Spent as a share of the budget (0 when nothing is spent; above 1 when over; infinite when
    /// last month's overspend left nothing this month and something was spent).
    public var fraction: Double {
        if limitMinor > 0 { return Double(max(0, spentMinor)) / Double(limitMinor) }
        return spentMinor > 0 ? .infinity : 0
    }

    /// Left to spend; negative when over.
    public var remainingMinor: Int { limitMinor - spentMinor }

    public var level: Level {
        if spentMinor > limitMinor { return .over }
        if fraction >= BudgetCalculator.nearLimitFraction { return .nearLimit }
        return .onTrack
    }
}

/// All of this month's budgets together, for Today.
public struct BudgetSummary: Hashable, Sendable {
    public var limitMinor: Int
    public var spentMinor: Int
    public var nearLimitCount: Int
    public var overCount: Int

    /// Left across all budgets; negative when over in total.
    public var remainingMinor: Int { limitMinor - spentMinor }

    public init(limitMinor: Int, spentMinor: Int, nearLimitCount: Int, overCount: Int) {
        self.limitMinor = limitMinor
        self.spentMinor = spentMinor
        self.nearLimitCount = nearLimitCount
        self.overCount = overCount
    }

    /// Nil without any budget.
    public init?(_ statuses: [BudgetStatus]) {
        guard !statuses.isEmpty else { return nil }
        limitMinor = statuses.reduce(0) { $0 + $1.limitMinor }
        // A category with refunds counts as nothing spent, not as money back for the others.
        spentMinor = statuses.reduce(0) { $0 + max(0, $1.spentMinor) }
        nearLimitCount = statuses.filter { $0.level == .nearLimit }.count
        overCount = statuses.filter { $0.level == .over }.count
    }
}

public enum BudgetCalculator {
    /// From this share of a budget on, the category is shown as close to its limit.
    public static let nearLimitFraction = 0.8

    /// What can be spent each day for the rest of `month` (today included) to stay within the
    /// budget. Nil with nothing left, or when `now` isn't in the month.
    public static func dailyAllowanceMinor(remainingMinor: Int, month: DateInterval, now: Date,
                                           calendar: Calendar = .current) -> Int? {
        guard remainingMinor > 0, now >= month.start, now < month.end else { return nil }
        let today = calendar.startOfDay(for: now)
        let daysLeft = max(1, calendar.dateComponents([.day], from: today, to: month.end).day ?? 1)
        return remainingMinor / daysLeft
    }

    /// Categories a budget can be set for: the ones that count as spending, the user's own included
    /// (worked out each time, as those can be added and deleted).
    public static var budgetableCategories: [SpendCategory] { SpendCategory.allCases.filter { $0 != .transfer && $0 != .income } }

    /// A status for every category with a budget (positive set amount), most used first.
    ///
    /// - Parameter rollover: What each budget carries in from last month
    ///   (`BudgetRollover.carries`); the limit is the set amount plus it, never below 0.
    public static func statuses(budgets: [SpendCategory: Int], spending: [CategorySpend],
                                rollover: [SpendCategory: Int] = [:]) -> [BudgetStatus] {
        let spent = Dictionary(spending.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        return budgets
            .filter { $0.value > 0 && budgetableCategories.contains($0.key) }
            .map { category, setMinor in
                let limit = BudgetRollover.limitMinor(setMinor: setMinor, carriedMinor: rollover[category] ?? 0)
                return BudgetStatus(category: category, limitMinor: limit, spentMinor: spent[category] ?? 0,
                                    rolledOverMinor: limit - setMinor)
            }
            .sorted { $0.fraction != $1.fraction ? $0.fraction > $1.fraction : $0.category.rawValue < $1.category.rawValue }
    }

    /// Budgets as stored (category raw value → minor units). Unknown categories and non-positive
    /// amounts are dropped, so a value written by a newer app version can't break this one.
    public static func decode(_ stored: [String: Int]) -> [SpendCategory: Int] {
        var budgets: [SpendCategory: Int] = [:]
        for (raw, amount) in stored {
            // A deleted category of the user's reads as Other; its budget goes rather than becoming Other's.
            guard amount > 0, let category = SpendCategory(rawValue: raw), category.rawValue == raw,
                  budgetableCategories.contains(category) else { continue }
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

extension BudgetCalculator {
    /// Budgets that suggestions round up to (£5).
    public static let averageRoundingMinor = 500

    /// Budgets from past spending: each category's average over the `months` full months before
    /// `month`, rounded up to the next £5. Only months with any transactions count (a month before
    /// DayLedger had a bank isn't a month of spending nothing). Categories with no net spending
    /// are left out, as are transfers and income.
    public static func averageBudgets(from transactions: [BankTransaction], before month: DateInterval,
                                      months: Int = 3, calendar: Calendar = .current) -> [SpendCategory: Int] {
        var totals: [SpendCategory: Int] = [:]
        var counted = 0
        var current = month
        for _ in 0..<max(0, months) {
            current = SpendingInsights.previousMonth(before: current, calendar: calendar)
            let inMonth = transactions.filter { $0.timestamp >= current.start && $0.timestamp < current.end }
            guard !inMonth.isEmpty else { continue }
            counted += 1
            for spend in SpendingInsights.byCategory(inMonth) where budgetableCategories.contains(spend.category) {
                totals[spend.category, default: 0] += spend.amountMinor
            }
        }
        guard counted > 0 else { return [:] }
        var budgets: [SpendCategory: Int] = [:]
        for (category, total) in totals {
            let average = Double(total) / Double(counted)
            let rounded = Int((average / Double(averageRoundingMinor)).rounded(.up)) * averageRoundingMinor
            if rounded > 0 { budgets[category] = rounded }
        }
        return budgets
    }
}
