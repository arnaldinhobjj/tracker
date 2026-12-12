import Foundation

/// A finished month told as a short story: what was spent against the month before, the top
/// category, the lightest day, the longest streak and the category that changed most.
///
/// Uses the same rules as every other total (`SpendingCalculator`): debits count except
/// transfers, refunds reduce spending, transactions the user left out never count.
public struct MonthlyRecap: Hashable, Sendable {
    /// One screen of the story.
    public enum Page: String, CaseIterable, Sendable {
        case total, topCategory, bestDay, streak, biggestChange
    }

    /// The month's longest run of good days.
    public struct Streak: Hashable, Sendable {
        public enum Kind: String, Sendable {
            /// Days within the daily allowance (needs budgets).
            case withinAllowance
            /// Days with nothing spent.
            case noSpend
        }

        public var kind: Kind
        public var days: Int

        public init(kind: Kind, days: Int) {
            self.kind = kind
            self.days = days
        }
    }

    /// The month the story is about.
    public var month: DateInterval
    /// Net spend in the month. Always positive (there is no recap of a month without spending).
    public var totalMinor: Int
    /// Net spend in the month before. Nil when DayLedger doesn't have (almost) all of that month.
    public var previousTotalMinor: Int?
    /// The category with the most spending.
    public var topCategory: CategorySpend?
    /// The lightest day among the days with spending, once two or more days had any.
    public var bestDay: DailySpend?
    /// Days of the month with no net spending (counted from the first transaction DayLedger has).
    public var noSpendDays: Int
    /// The longest run of two or more good days.
    public var streak: Streak?
    /// The category whose spending moved most against the month before, up or down.
    public var biggestChange: CategoryChange?

    public init(month: DateInterval, totalMinor: Int, previousTotalMinor: Int? = nil, topCategory: CategorySpend? = nil,
                bestDay: DailySpend? = nil, noSpendDays: Int = 0, streak: Streak? = nil, biggestChange: CategoryChange? = nil) {
        self.month = month
        self.totalMinor = totalMinor
        self.previousTotalMinor = previousTotalMinor
        self.topCategory = topCategory
        self.bestDay = bestDay
        self.noSpendDays = noSpendDays
        self.streak = streak
        self.biggestChange = biggestChange
    }

    /// The screens there is something to say on, in order. The total always comes first.
    public var pages: [Page] {
        Page.allCases.filter { page in
            switch page {
            case .total: true
            case .topCategory: topCategory != nil
            case .bestDay: bestDay != nil
            case .streak: streak != nil
            case .biggestChange: biggestChange != nil
            }
        }
    }

    /// The top category's share of the month, from 0 to 1.
    public var topCategoryShare: Double? {
        guard let topCategory, totalMinor > 0 else { return nil }
        return min(1, Double(topCategory.amountMinor) / Double(totalMinor))
    }

    /// The month's total minus the month before's. Nil without a month before to compare with.
    public var changeFromPreviousMinor: Int? {
        previousTotalMinor.map { totalMinor - $0 }
    }

    // MARK: Building

    /// The month before counts as known when DayLedger's first transaction is no later than this
    /// many days into it (banks rarely have something on the 1st itself).
    public static let previousMonthGraceDays = 7
    /// A streak shorter than this isn't worth a screen.
    public static let minimumStreakDays = 2
    /// A category has to move by at least this much (minor units) to be the biggest change.
    public static let minimumChangeMinor = 100

    /// The recap of `month`, from `transactions` (which should cover that month and the one
    /// before) and the budgets as they are now.
    ///
    /// - Parameter firstTransaction: The earliest transaction DayLedger has at all. Days before
    ///   it are unknown rather than "no spend", and it decides whether the month before is
    ///   complete enough to compare with. Nil: the earliest of `transactions`.
    /// - Returns: Nil when the month has no net spending: nothing to tell.
    public static func make(from transactions: [BankTransaction], budgets: [SpendCategory: Int] = [:], month: DateInterval,
                            firstTransaction: Date? = nil, calendar: Calendar = .current) -> MonthlyRecap? {
        let inMonth = transactions.filter { $0.timestamp >= month.start && $0.timestamp < month.end }
        let total = SpendingCalculator.netSpendMinor(inMonth)
        guard total > 0, let first = firstTransaction ?? transactions.map(\.timestamp).min() else { return nil }

        let categories = SpendingInsights.byCategory(inMonth)
        var recap = MonthlyRecap(month: month, totalMinor: total, topCategory: categories.first)

        // The month before, when (almost) all of it is known.
        let previous = SpendingInsights.previousMonth(before: month, calendar: calendar)
        let knownFrom = calendar.date(byAdding: .day, value: previousMonthGraceDays, to: previous.start) ?? previous.start
        if first < knownFrom {
            let before = transactions.filter { $0.timestamp >= previous.start && $0.timestamp < previous.end }
            recap.previousTotalMinor = max(0, SpendingCalculator.netSpendMinor(before))
            recap.biggestChange = biggestChange(current: categories, previous: SpendingInsights.byCategory(before))
        }

        // Days are counted from the first transaction on: earlier days are unknown.
        let lastMoment = month.end.addingTimeInterval(-1)
        let firstDay = calendar.startOfDay(for: first)
        let days = SpendingInsights.daily(inMonth, in: month, now: lastMoment, calendar: calendar).filter { $0.day >= firstDay }
        let spendingDays = days.filter { $0.amountMinor > 0 }
        if spendingDays.count >= 2 {
            recap.bestDay = spendingDays.min { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.day < $1.day }
        }
        recap.noSpendDays = days.filter { $0.amountMinor <= 0 }.count
        recap.streak = streak(inMonth, days: days, budgets: budgets, month: month, calendar: calendar)
        return recap
    }

    /// The category whose net spend moved most between two periods, up or down, by at least
    /// `minimumChangeMinor`. A category missing from one side counts as nothing spent there. On a
    /// tie, the first by name.
    static func biggestChange(current: [CategorySpend], previous: [CategorySpend]) -> CategoryChange? {
        let now = Dictionary(current.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        let before = Dictionary(previous.map { ($0.category, $0.amountMinor) }, uniquingKeysWith: +)
        return Set(now.keys).union(before.keys)
            .map { CategoryChange(category: $0, currentMinor: now[$0] ?? 0, previousMinor: before[$0] ?? 0) }
            .filter { abs($0.changeMinor) >= minimumChangeMinor }
            .min { a, b in
                abs(a.changeMinor) != abs(b.changeMinor) ? abs(a.changeMinor) > abs(b.changeMinor)
                    : a.category.rawValue < b.category.rawValue
            }
    }

    /// With budgets: the longest run of days within the daily allowance (what was left in all
    /// budgets that morning, shared over the days left in the month, as on Today). Without
    /// budgets: the longest run of days with nothing spent. (A day with nothing spent is always
    /// within the allowance, so with budgets the first is never the shorter of the two.)
    static func streak(_ inMonth: [BankTransaction], days: [DailySpend], budgets: [SpendCategory: Int], month: DateInterval,
                       calendar: Calendar) -> Streak? {
        let limits = budgets.filter { $0.value > 0 && BudgetCalculator.budgetableCategories.contains($0.key) }
        let limitMinor = limits.values.reduce(0, +)
        if limitMinor > 0 {
            var byDay: [Date: [SpendCategory: Int]] = [:]
            for transaction in inMonth where limits[transaction.category] != nil {
                let amount: Int
                if SpendingCalculator.isSpend(transaction) {
                    amount = transaction.amountMinor
                } else if SpendingCalculator.isRefund(transaction) {
                    amount = -transaction.amountMinor
                } else {
                    continue
                }
                byDay[calendar.startOfDay(for: transaction.timestamp), default: [:]][transaction.category, default: 0] += amount
            }
            var totals: [SpendCategory: Int] = [:]
            var run = 0
            var best = 0
            for day in days {
                // A category in credit counts as nothing spent, not as money for the others.
                let spentBefore = totals.values.reduce(0) { $0 + max(0, $1) }
                for (category, amount) in byDay[day.day] ?? [:] {
                    totals[category, default: 0] += amount
                }
                let spent = totals.values.reduce(0) { $0 + max(0, $1) } - spentBefore
                let allowance = BudgetCalculator.dailyAllowanceMinor(remainingMinor: limitMinor - spentBefore, month: month,
                                                                     now: day.day, calendar: calendar) ?? 0
                run = spent <= allowance ? run + 1 : 0
                best = max(best, run)
            }
            return best >= minimumStreakDays ? Streak(kind: .withinAllowance, days: best) : nil
        }

        var run = 0
        var best = 0
        for day in days {
            run = day.amountMinor <= 0 ? run + 1 : 0
            best = max(best, run)
        }
        return best >= minimumStreakDays ? Streak(kind: .noSpend, days: best) : nil
    }
}

/// When last month's recap is offered: by a banner during the first week of the new month,
/// until it is dismissed. (The recap itself stays reachable all month.)
public enum MonthlyRecapOffer {
    /// The banner shows from the 1st up to and including this day of the month.
    public static let lastBannerDay = 7

    /// The month a recap opened at `now` is about: the last finished one.
    public static func recapMonth(now: Date, calendar: Calendar = .current) -> DateInterval {
        SpendingInsights.previousMonth(before: SpendingInsights.month(containing: now, calendar: calendar), calendar: calendar)
    }

    /// A stable name for a month ("2026-11"), to remember which recap's banner was dismissed.
    public static func key(for month: DateInterval, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month], from: month.start)
        let monthNumber = parts.month ?? 0
        return "\(parts.year ?? 0)-\(monthNumber < 10 ? "0" : "")\(monthNumber)"
    }

    /// Whether the banner for last month's recap should show at `now`.
    ///
    /// - Parameter dismissedKey: The `key(for:)` of the last recap whose banner the user closed.
    public static func showsBanner(now: Date, dismissedKey: String?, calendar: Calendar = .current) -> Bool {
        guard calendar.component(.day, from: now) <= lastBannerDay else { return false }
        return dismissedKey != key(for: recapMonth(now: now, calendar: calendar), calendar: calendar)
    }
}
