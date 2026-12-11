import Foundation
import SharedModels

/// When the weekly summary is next shown, and what it says.
struct WeeklySummaryPlan: Equatable {
    let fireDate: Date
    let body: String

    /// Sunday at 18:00.
    static let weekday = 1
    static let hour = 18
    /// Weeks in the "usual week" the summary compares with.
    static let averageWeeks = 4
    /// Days before the week a merchant must not have been paid in to count as new.
    static let newMerchantHistoryDays = 365

    /// The next Sunday at 18:00. Within a day of it, the body has the week's figures so far (this
    /// week Monday to Sunday against last week, and the top category); further off, a general line
    /// that's replaced with real figures when the app updates on Saturday or Sunday. Nil with no
    /// transactions at all: there would be nothing to summarise.
    static func make(transactions: (Date, Date) -> [BankTransaction], hasTransactions: Bool, firstDay: Date? = nil, now: Date,
                     calendar: Calendar = .current) -> WeeklySummaryPlan? {
        guard hasTransactions,
              let fire = calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: 0, weekday: weekday),
                                           matchingPolicy: .nextTime) else { return nil }
        guard fire.timeIntervalSince(now) <= 24 * 60 * 60 else {
            return WeeklySummaryPlan(fireDate: fire, body: String(localized: "Tap to see how your week went."))
        }
        let sunday = calendar.startOfDay(for: fire)
        guard let monday = calendar.date(byAdding: .day, value: -6, to: sunday),
              let nextMonday = calendar.date(byAdding: .day, value: 1, to: sunday),
              let lastMonday = calendar.date(byAdding: .day, value: -7, to: monday) else { return nil }
        let thisWeek = transactions(monday, nextMonday)
        let lastWeek = transactions(lastMonday, monday)
        // Finished days this week (before today) since DayLedger's first transaction.
        let daily = SpendingInsights.daily(thisWeek, in: DateInterval(start: monday, end: nextMonday), now: now, calendar: calendar)
        let noSpend = firstDay.flatMap { SpendingInsights.noSpendDays(daily, since: $0, before: now, calendar: calendar) }?.count ?? 0
        let average = calendar.date(byAdding: .day, value: -7 * averageWeeks, to: monday).flatMap { start in
            SpendingInsights.averageWeekMinor(transactions(start, monday), weeks: averageWeeks, before: monday, firstDay: firstDay,
                                              calendar: calendar)
        }
        // New against the weeks before, once DayLedger's history goes back before last week.
        let newMerchants = calendar.date(byAdding: .day, value: -newMerchantHistoryDays, to: monday).map { start in
            SpendingInsights.newMerchants(thisWeek, earlier: transactions(start, monday),
                                          hasEarlierHistory: firstDay.map { $0 < lastMonday } ?? false).count
        } ?? 0
        return WeeklySummaryPlan(fireDate: fire, body: body(thisWeek: thisWeek, lastWeek: lastWeek, noSpendDays: noSpend,
                                                            daily: daily, averageWeekMinor: average, newMerchants: newMerchants,
                                                            calendar: calendar))
    }

    static func body(thisWeek: [BankTransaction], lastWeek: [BankTransaction], noSpendDays: Int = 0,
                     daily: [DailySpend] = [], averageWeekMinor: Int? = nil, newMerchants: Int = 0,
                     calendar: Calendar = .current) -> String {
        let spent = max(0, SpendingCalculator.netSpendMinor(thisWeek))
        let before = max(0, SpendingCalculator.netSpendMinor(lastWeek))
        let spentText = MoneyFormatting.string(minorUnits: spent)
        let difference = spent - before
        let headline: String
        if lastWeek.isEmpty {
            headline = String(localized: "You spent \(spentText) this week.")
        } else if difference > 0 {
            headline = String(localized: "You spent \(spentText) this week, \(MoneyFormatting.string(minorUnits: difference)) more than last week.")
        } else if difference < 0 {
            headline = String(localized: "You spent \(spentText) this week, \(MoneyFormatting.string(minorUnits: -difference)) less than last week.")
        } else {
            headline = String(localized: "You spent \(spentText) this week, the same as last week.")
        }
        var text = headline
        // Against the four weeks before; skipped without that much history.
        if let average = averageWeekMinor, average > 0 {
            let change = spent - average
            if abs(change) < 100 {
                text += " " + String(localized: "About your weekly average.")
            } else if change > 0 {
                text += " " + String(localized: "\(MoneyFormatting.string(minorUnits: change)) above your weekly average.")
            } else {
                text += " " + String(localized: "\(MoneyFormatting.string(minorUnits: -change)) below your weekly average.")
            }
        }
        // Sorted biggest first.
        let categories = SpendingInsights.byCategory(thisWeek)
        if let top = categories.first {
            text += " " + String(localized: "Most on \(top.category.displayName) (\(MoneyFormatting.string(minorUnits: top.amountMinor))).")
        }
        if spent > 0 {
            text += " " + String(localized: "About \(MoneyFormatting.string(minorUnits: Int((Double(spent) / 7).rounded()))) a day.")
        }
        let weekend = SpendingInsights.weekendMinor(thisWeek, calendar: calendar)
        if weekend > 0, weekend < spent {
            text += " " + String(localized: "\(MoneyFormatting.string(minorUnits: weekend)) at the weekend.")
        }
        let refunds = SpendingInsights.refunds(thisWeek)
        if refunds.count > 0 {
            text += " " + String(localized: "\(MoneyFormatting.string(minorUnits: refunds.totalMinor)) back in refunds.")
        }
        let purchases = SpendingInsights.purchaseCount(thisWeek)
        if purchases == 1 {
            text += " " + String(localized: "1 purchase.")
        } else if purchases > 1 {
            text += " " + String(localized: "\(purchases) purchases.")
            if let average = SpendingInsights.averagePurchaseMinor(thisWeek) {
                text += " " + String(localized: "Average purchase: \(MoneyFormatting.string(minorUnits: average)).")
            }
        }
        let lastWeekCategories = Dictionary(SpendingInsights.byCategory(lastWeek).map { ($0.category, $0.amountMinor) },
                                            uniquingKeysWith: +)
        if let rise = SpendingInsights.biggestCategoryRise(current: categories, previous: lastWeekCategories) {
            text += " " + String(localized: "\(rise.category.displayName) up \(MoneyFormatting.string(minorUnits: rise.changeMinor)) on last week.")
        }
        // Only worth naming among several purchases.
        if thisWeek.filter(SpendingCalculator.isSpend).count > 1,
           let biggest = SpendingInsights.biggestPurchases(thisWeek, limit: 1).first {
            text += " " + String(localized: "Biggest: \(biggest.merchant) (\(MoneyFormatting.string(minorUnits: biggest.amountMinor))).")
        }
        if let often = SpendingInsights.mostFrequentMerchant(thisWeek) {
            text += " " + String(localized: "Most often: \(often.merchant) (\(often.paymentCount) times).")
        }
        if let busiest = SpendingInsights.busiestDay(thisWeek, calendar: calendar) {
            var style = Date.FormatStyle.dateTime.weekday(.wide)
            style.timeZone = calendar.timeZone
            text += " " + String(localized: "Busiest day: \(busiest.day.formatted(style)) (\(busiest.count) purchases).")
        }
        let cash = SpendingInsights.cashWithdrawals(thisWeek)
        if cash.count > 0 {
            text += " " + String(localized: "\(MoneyFormatting.string(minorUnits: cash.totalMinor)) taken out in cash.")
        }
        // Only worth naming when spending fell on more than one day.
        if daily.filter({ $0.amountMinor > 0 }).count > 1, let day = SpendingInsights.mostExpensiveDay(daily) {
            var style = Date.FormatStyle.dateTime.weekday(.wide)
            style.timeZone = calendar.timeZone
            text += " " + String(localized: "Most expensive day: \(day.day.formatted(style)) (\(MoneyFormatting.string(minorUnits: day.amountMinor))).")
        }
        if newMerchants == 1 {
            text += " " + String(localized: "1 new merchant.")
        } else if newMerchants > 1 {
            text += " " + String(localized: "\(newMerchants) new merchants.")
        }
        if noSpendDays == 1 {
            text += " " + String(localized: "1 no-spend day.")
        } else if noSpendDays > 1 {
            text += " " + String(localized: "\(noSpendDays) no-spend days.")
        }
        return text
    }
}

/// Settings → Notifications → Weekly summary: Sunday evening, this week's spending against last
/// week's. Made on this iPhone from its own data; nothing is sent anywhere.
@MainActor
final class WeeklySummaryService {
    static let notificationID = "app.dayledger.weekly-summary"

    private let settings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    private var scheduled: WeeklySummaryPlan?

    init(settings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, calendar: Calendar = .current) {
        self.settings = settings
        self.repository = repository
        self.scheduler = scheduler
        self.calendar = calendar
    }

    /// Turns the summary on (asking for permission first) or off. Returns whether it is on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            guard await scheduler.requestAuthorization() else {
                settings.weeklySummaryEnabled = false
                await update()
                return false
            }
        }
        settings.weeklySummaryEnabled = enabled
        await update()
        return enabled
    }

    /// Brings the scheduled notification in line with the latest figures and settings.
    func update(now: Date = Date()) async {
        let repository = repository
        guard settings.weeklySummaryEnabled,
              let plan = WeeklySummaryPlan.make(transactions: { repository.transactions(from: $0, to: $1) },
                                                hasTransactions: repository.earliestTransactionDate() != nil,
                                                firstDay: repository.earliestTransactionDate(),
                                                now: now, calendar: calendar) else {
            if scheduled != nil || !settings.weeklySummaryEnabled {
                scheduler.cancel(id: Self.notificationID)
            }
            scheduled = nil
            return
        }
        guard plan != scheduled else { return }
        scheduled = plan
        await scheduler.schedule(id: Self.notificationID, title: String(localized: "Your week"), body: plan.body, at: plan.fireDate)
    }
}
