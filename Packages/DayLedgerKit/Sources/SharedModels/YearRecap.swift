import Foundation

/// A calendar year told as a short story: what was spent against the same dates the year before,
/// the top categories and merchants, the biggest and quietest month, the longest good run, the
/// days with nothing spent and how many payments there were.
///
/// Uses the same rules as every other total (`SpendingCalculator`): debits count except
/// transfers, refunds reduce spending, transactions the user left out never count.
public struct YearRecap: Hashable, Sendable {
    /// One screen of the story.
    public enum Page: String, CaseIterable, Sendable {
        case total, topCategories, topMerchants, months, streak, noSpendDays, payments
    }

    /// The calendar year, e.g. 2026.
    public var year: Int
    /// What the story covers: 1 January up to the end of the year, or up to now while the year
    /// is still running (the banner starts on 15 December).
    public var period: DateInterval
    /// The period runs to 31 December.
    public var isWholeYear: Bool
    /// Net spend in the period. Always positive.
    public var totalMinor: Int
    /// Net spend over the same dates the year before. Nil when DayLedger doesn't have (almost)
    /// all of them.
    public var previousTotalMinor: Int?
    /// Up to three categories with the most spending, largest first.
    public var topCategories: [CategorySpend]
    /// Up to three merchants with the most spending, largest first.
    public var topMerchants: [MerchantSpend]
    /// The finished, fully known month with the most spending (with two or more such months).
    public var biggestMonth: MonthlySpend?
    /// The finished, fully known month with the least spending (with two or more such months).
    public var quietestMonth: MonthlySpend?
    /// The longest run of two or more good days.
    public var streak: MonthlyRecap.Streak?
    /// Finished days with no net spending, counted from the first transaction DayLedger has.
    public var noSpendDays: Int
    /// Payments counted in spending (refunds and transfers aren't payments).
    public var paymentCount: Int

    public init(year: Int, period: DateInterval, isWholeYear: Bool, totalMinor: Int, previousTotalMinor: Int? = nil,
                topCategories: [CategorySpend] = [], topMerchants: [MerchantSpend] = [], biggestMonth: MonthlySpend? = nil,
                quietestMonth: MonthlySpend? = nil, streak: MonthlyRecap.Streak? = nil, noSpendDays: Int = 0,
                paymentCount: Int = 0) {
        self.year = year
        self.period = period
        self.isWholeYear = isWholeYear
        self.totalMinor = totalMinor
        self.previousTotalMinor = previousTotalMinor
        self.topCategories = topCategories
        self.topMerchants = topMerchants
        self.biggestMonth = biggestMonth
        self.quietestMonth = quietestMonth
        self.streak = streak
        self.noSpendDays = noSpendDays
        self.paymentCount = paymentCount
    }

    /// The screens there is something to say on, in order. The total always comes first.
    public var pages: [Page] {
        Page.allCases.filter { page in
            switch page {
            case .total: true
            case .topCategories: !topCategories.isEmpty
            case .topMerchants: !topMerchants.isEmpty
            case .months: biggestMonth != nil && quietestMonth != nil
            case .streak: streak != nil
            case .noSpendDays: noSpendDays > 0
            case .payments: paymentCount > 0
            }
        }
    }

    /// The period's total minus the same dates the year before. Nil without them.
    public var changeFromPreviousMinor: Int? {
        previousTotalMinor.map { totalMinor - $0 }
    }

    /// A category's share of the period's spending, from 0 to 1.
    public func share(of category: CategorySpend) -> Double {
        guard totalMinor > 0 else { return 0 }
        return min(1, max(0, Double(category.amountMinor) / Double(totalMinor)))
    }

    // MARK: Building

    /// A year story needs at least this many months of history inside the year.
    public static let minimumMonths = 3
    /// How many categories and merchants the story names.
    public static let topCount = 3
    /// A month (or last year's stretch) counts as known when DayLedger's first transaction is no
    /// later than this many days into it (banks rarely have something on the 1st itself).
    public static let graceDays = MonthlyRecap.previousMonthGraceDays

    /// The recap of `year`, from `transactions` (which should cover that year and, for the
    /// comparison, the year before) and the budgets as they are now.
    ///
    /// - Parameters:
    ///   - year: The calendar year (`YearRecapOffer.recapYear(now:)`).
    ///   - now: Days from now on haven't happened yet; today itself isn't finished.
    ///   - firstTransaction: The earliest transaction DayLedger has at all. Days before it are
    ///     unknown rather than "no spend". Nil: the earliest of `transactions`.
    /// - Returns: Nil when the year has no net spending, or DayLedger has less than
    ///   `minimumMonths` of it.
    public static func make(from transactions: [BankTransaction], budgets: [SpendCategory: Int] = [:], year: DateInterval,
                            now: Date, firstTransaction: Date? = nil, calendar: Calendar = .current) -> YearRecap? {
        let end = min(now, year.end)
        guard end > year.start, let first = firstTransaction ?? transactions.map(\.timestamp).min() else { return nil }
        let period = DateInterval(start: year.start, end: end)
        let inPeriod = transactions.filter { $0.timestamp >= period.start && $0.timestamp < period.end }
        let total = SpendingCalculator.netSpendMinor(inPeriod)
        guard total > 0 else { return nil }

        // Enough history: three months between the first known day of the year and the end.
        let knownFrom = max(calendar.startOfDay(for: first), year.start)
        guard let enough = calendar.date(byAdding: .month, value: minimumMonths, to: knownFrom), enough <= end else { return nil }

        var recap = YearRecap(year: calendar.component(.year, from: year.start), period: period, isWholeYear: end >= year.end,
                              totalMinor: total,
                              topCategories: Array(SpendingInsights.byCategory(inPeriod).prefix(topCount)),
                              topMerchants: SpendingInsights.topMerchants(inPeriod, limit: topCount),
                              paymentCount: inPeriod.filter(SpendingCalculator.isSpend).count)

        // The same dates last year, when (almost) all of them are known.
        if let lastStart = calendar.date(byAdding: .year, value: -1, to: period.start),
           let lastEnd = calendar.date(byAdding: .year, value: -1, to: period.end),
           let knownBy = calendar.date(byAdding: .day, value: graceDays, to: lastStart), first < knownBy {
            recap.previousTotalMinor = max(0, SpendingCalculator.netSpendMinor(
                transactions.filter { $0.timestamp >= lastStart && $0.timestamp < lastEnd }))
        }

        // Biggest and quietest of the finished months DayLedger has (almost) all of.
        let months = finishedMonths(in: period, knownFrom: first, calendar: calendar).map { month in
            MonthlySpend(month: month.start, amountMinor: SpendingCalculator.netSpendMinor(
                inPeriod.filter { $0.timestamp >= month.start && $0.timestamp < month.end }))
        }
        if months.count >= 2 {
            recap.biggestMonth = months.max { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.month > $1.month }
            recap.quietestMonth = months.min { $0.amountMinor != $1.amountMinor ? $0.amountMinor < $1.amountMinor : $0.month < $1.month }
        }

        // Finished days only: today can still bring spending.
        let firstDay = calendar.startOfDay(for: first)
        let lastFinished = calendar.startOfDay(for: end).addingTimeInterval(-1)
        let days = lastFinished < period.start ? []
            : SpendingInsights.daily(inPeriod, in: period, now: lastFinished, calendar: calendar).filter { $0.day >= firstDay }
        recap.noSpendDays = days.filter { $0.amountMinor <= 0 }.count
        recap.streak = streak(inPeriod, knownFrom: max(firstDay, year.start), days: days, budgets: budgets, end: end,
                              calendar: calendar)
        return recap
    }

    /// The months of `period` that have ended by its end and that DayLedger knows (almost) from
    /// their first day.
    static func finishedMonths(in period: DateInterval, knownFrom first: Date, calendar: Calendar) -> [DateInterval] {
        var result: [DateInterval] = []
        var month = SpendingInsights.month(containing: period.start, calendar: calendar)
        while month.end <= period.end {
            if let knownBy = calendar.date(byAdding: .day, value: graceDays, to: month.start), first < knownBy {
                result.append(month)
            }
            month = SpendingInsights.nextMonth(after: month, calendar: calendar)
        }
        return result
    }

    /// With budgets: the longest run of days within the daily allowance (`underBudgetStreak`, as
    /// on Today). Without budgets: the longest run of days with nothing spent.
    ///
    /// - Parameter knownFrom: The first day of the period DayLedger knows. Days from there count,
    ///   even before the period's first payment.
    static func streak(_ inPeriod: [BankTransaction], knownFrom: Date, days: [DailySpend], budgets: [SpendCategory: Int],
                       end: Date, calendar: Calendar) -> MonthlyRecap.Streak? {
        // `underBudgetStreak` starts on the earliest transaction it is given: a left-out, empty
        // marker on the first known day makes it start there instead of at the first payment.
        let start = BankTransaction(id: "yearRecap.knownFrom", accountID: "", merchant: "", rawDescription: "", amountMinor: 0,
                                    direction: .debit, bankCategory: "", category: .other, timestamp: knownFrom,
                                    hasTime: false, isPending: false, isExcludedFromSpending: true)
        // Passing the period's end as "now" counts every finished day: the day `end` falls in
        // is today (unfinished) or, at the end of the year, the first day after it.
        if let underBudget = BudgetCalculator.underBudgetStreak(inPeriod + [start], budgets: budgets, now: end,
                                                                calendar: calendar) {
            return underBudget.bestDays >= MonthlyRecap.minimumStreakDays
                ? MonthlyRecap.Streak(kind: .withinAllowance, days: underBudget.bestDays) : nil
        }
        let hasBudgets = budgets.contains { $0.value > 0 && BudgetCalculator.budgetableCategories.contains($0.key) }
        guard !hasBudgets else { return nil }
        var run = 0
        var best = 0
        for day in days {
            run = day.amountMinor <= 0 ? run + 1 : 0
            best = max(best, run)
        }
        return best >= MonthlyRecap.minimumStreakDays ? MonthlyRecap.Streak(kind: .noSpend, days: best) : nil
    }
}

/// When the year story is offered: by the recap banner from 15 December to 15 January, until it
/// is closed or opened from the banner.
public enum YearRecapOffer {
    /// The banner shows from this day of December...
    public static let firstDecemberDay = 15
    /// ...up to and including this day of January.
    public static let lastJanuaryDay = 15

    /// The year whose story is told at `now`: last year in January, this year otherwise.
    public static func recapYear(now: Date, calendar: Calendar = .current) -> DateInterval {
        let reference = calendar.component(.month, from: now) == 1
            ? calendar.date(byAdding: .year, value: -1, to: now) ?? now : now
        return calendar.dateInterval(of: .year, for: reference) ?? DateInterval(start: now, duration: 0)
    }

    /// Whether `now` falls in the offer window, 15 December to 15 January.
    public static func isInWindow(now: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.month, .day], from: now)
        switch (parts.month, parts.day) {
        case (12, let day?): return day >= firstDecemberDay
        case (1, let day?): return day <= lastJanuaryDay
        default: return false
        }
    }

    /// A stable name for a year ("2026"), to remember which year's banner was closed.
    public static func key(for year: DateInterval, calendar: Calendar = .current) -> String {
        String(calendar.component(.year, from: year.start))
    }

    /// Whether the banner for the year's story should show at `now`.
    ///
    /// - Parameter dismissedKey: The `key(for:)` of the last year whose banner the user closed.
    public static func showsBanner(now: Date, dismissedKey: String?, calendar: Calendar = .current) -> Bool {
        isInWindow(now: now, calendar: calendar) && dismissedKey != key(for: recapYear(now: now, calendar: calendar), calendar: calendar)
    }
}

/// What a shareable image of a year story screen may show: like `ShareCardContent`, only
/// percentages, counts, category names and dates, never an amount, a merchant or a balance.
/// Each case holds just those values, so an amount has nowhere to go.
public enum YearRecapShareContent: Hashable, Sendable {
    /// Spending against the same dates the year before, as a whole percentage (-12 is 12% less).
    /// Nil without them to compare with, or when nothing was spent then.
    case total(year: Int, changePercent: Int?, paymentCount: Int)
    /// The top categories with their whole-percentage shares of the year, largest first.
    case topCategories(year: Int, categories: [SpendCategory], sharePercents: [Int])
    /// The biggest and quietest months (their first days).
    case months(year: Int, biggest: Date, quietest: Date)
    /// The longest run of good days.
    case streak(year: Int, kind: MonthlyRecap.Streak.Kind, days: Int)
    /// Days with nothing spent.
    case noSpendDays(year: Int, days: Int)
    /// How many payments there were.
    case payments(year: Int, count: Int)

    /// The card for one screen of a year story. Nil in sample-data mode (sample figures are never
    /// shared), for the merchants screen (merchants are never shared), or when the recap has
    /// nothing for that screen.
    public static func page(_ recap: YearRecap, _ page: YearRecap.Page, isSampleData: Bool) -> YearRecapShareContent? {
        guard !isSampleData else { return nil }
        switch page {
        case .total:
            let change = recap.previousTotalMinor.flatMap { previous in
                previous > 0 ? ShareCardContent.percent(recap.totalMinor - previous, of: previous) : nil
            }
            return .total(year: recap.year, changePercent: change, paymentCount: recap.paymentCount)
        case .topCategories:
            guard !recap.topCategories.isEmpty else { return nil }
            return .topCategories(year: recap.year, categories: recap.topCategories.map(\.category),
                                  sharePercents: recap.topCategories.map { Int((recap.share(of: $0) * 100).rounded()) })
        case .topMerchants:
            return nil
        case .months:
            guard let biggest = recap.biggestMonth, let quietest = recap.quietestMonth else { return nil }
            return .months(year: recap.year, biggest: biggest.month, quietest: quietest.month)
        case .streak:
            guard let streak = recap.streak else { return nil }
            return .streak(year: recap.year, kind: streak.kind, days: streak.days)
        case .noSpendDays:
            guard recap.noSpendDays > 0 else { return nil }
            return .noSpendDays(year: recap.year, days: recap.noSpendDays)
        case .payments:
            guard recap.paymentCount > 0 else { return nil }
            return .payments(year: recap.year, count: recap.paymentCount)
        }
    }

    /// The year the card is about.
    public var year: Int {
        switch self {
        case .total(let year, _, _), .topCategories(let year, _, _), .months(let year, _, _), .streak(let year, _, _),
             .noSpendDays(let year, _), .payments(let year, _):
            year
        }
    }
}
