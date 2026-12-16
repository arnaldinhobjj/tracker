import Foundation
import Observation
import SharedModels
import UserNotifications

/// When the weekly summary is next shown, and what it says.
struct WeeklySummaryPlan: Equatable {
    let fireDate: Date
    let body: String

    /// Sunday at 18:00, until the user picks another day and time (`NotificationPreferences`).
    static let weekday = 1
    static let hour = 18
    /// Weeks in the "usual week" the summary compares with.
    static let averageWeeks = 4
    /// Days before the week a merchant must not have been paid in to count as new.
    static let newMerchantHistoryDays = 365

    /// The next chosen day and time (Sunday at 18:00 unless the user picked another). Within a day
    /// of it, the body has the figures so far for the seven days that end on that day (Monday to
    /// Sunday for a Sunday summary) against the seven before, and the top category; further off, a
    /// general line that's replaced with real figures when the app updates in the day before.
    /// Nil with no transactions at all: there would be nothing to summarise.
    static func make(transactions: (Date, Date) -> [BankTransaction], hasTransactions: Bool, firstDay: Date? = nil, now: Date,
                     weekday: Int = WeeklySummaryPlan.weekday, minutesAfterMidnight: Int = WeeklySummaryPlan.hour * 60,
                     calendar: Calendar = .current) -> WeeklySummaryPlan? {
        let minutes = min(max(minutesAfterMidnight, 0), 24 * 60 - 1)
        guard hasTransactions,
              let fire = calendar.nextDate(after: now, matching: DateComponents(hour: minutes / 60, minute: minutes % 60, weekday: weekday),
                                           matchingPolicy: .nextTime) else { return nil }
        guard fire.timeIntervalSince(now) <= 24 * 60 * 60 else {
            return WeeklySummaryPlan(fireDate: fire, body: String(localized: "Tap to see how your week went."))
        }
        // The week is the seven days ending on the summary's day. The names fit the Sunday default.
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
            text += " " + String(localized: "Biggest: \(MerchantRenames.shown(biggest.merchant)) (\(MoneyFormatting.string(minorUnits: biggest.amountMinor))).")
        }
        if let often = SpendingInsights.mostFrequentMerchant(thisWeek) {
            text += " " + String(localized: "Most often: \(MerchantRenames.shown(often.merchant)) (\(often.paymentCount) times).")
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

/// Settings → Notifications → Weekly summary: once a week on the day and time the user picks
/// (Sunday evening at first), this week's spending against last week's. Made on this iPhone from its own data; nothing is sent anywhere.
@MainActor
final class WeeklySummaryService {
    static let notificationID = "app.dayledger.weekly-summary"

    private let settings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    /// Where the chosen day and time are kept. Nil keeps Sunday at 18:00.
    private let preferences: NotificationPreferences?
    private var scheduled: WeeklySummaryPlan?

    init(settings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, calendar: Calendar = .current,
         preferences: NotificationPreferences? = nil) {
        self.preferences = preferences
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
                                                now: now,
                                                weekday: preferences?.weeklySummaryWeekday ?? WeeklySummaryPlan.weekday,
                                                minutesAfterMidnight: preferences?.weeklySummaryMinutes ?? WeeklySummaryPlan.hour * 60,
                                                calendar: calendar) else {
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

/// Asks for the weekly review (`WeeklyReviewPresenter` shows it) when the weekly summary
/// notification is tapped. The request waits here until the app's screens are there to show it,
/// so a tap that launches the app isn't lost.
@MainActor
@Observable
final class WeeklyReviewLauncher {
    static let shared = WeeklyReviewLauncher()
    /// Launch argument that opens the review straight away, for UI tests.
    static let uiTestArgument = "-UITestWeeklyReview"

    /// True from the tap until the review is on screen.
    var isRequested: Bool
    /// Goes up each time a review closes after changing a category. `RootView` watches it to
    /// reload Today and Insights, which sit under the review's sheet and don't reappear.
    private(set) var savedChanges = 0
    func noteSavedChanges() { savedChanges += 1 }

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        isRequested = arguments.contains(Self.uiTestArgument)
    }

    /// Whether this tap opens the review: the weekly summary itself, not its "View insights"
    /// button (which goes to Insights only) and not a dismissal.
    nonisolated static func opensReview(notificationID: String, actionIdentifier: String) -> Bool {
        notificationID == NotificationRoute.weeklySummaryID && actionIdentifier == UNNotificationDefaultActionIdentifier
    }

    /// Asks for the review if the tap calls for it. Returns whether it did.
    @discardableResult
    func handle(notificationID: String, actionIdentifier: String = UNNotificationDefaultActionIdentifier) -> Bool {
        guard Self.opensReview(notificationID: notificationID, actionIdentifier: actionIdentifier) else { return false }
        isRequested = true
        return true
    }
}

/// The app's notification delegate once the weekly review is installed: everything goes on to
/// `ForegroundNotificationPresenter` as before (which opens the notification's screen), and a tap
/// on the weekly summary also asks for the review.
final class WeeklyReviewNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = WeeklyReviewNotificationDelegate()

    /// Puts this delegate in front of `ForegroundNotificationPresenter`. Must run before the app
    /// finishes launching, or the tap that launched it is missed.
    static func install() {
        // Creating the presenter registers the notifications' buttons.
        _ = ForegroundNotificationPresenter.shared
        UNUserNotificationCenter.current().delegate = shared
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        ForegroundNotificationPresenter.foregroundOptions
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        Task { @MainActor in
            WeeklyReviewLauncher.shared.handle(notificationID: id, actionIdentifier: action)
        }
        ForegroundNotificationPresenter.shared.userNotificationCenter(center, didReceive: response,
                                                                      withCompletionHandler: completionHandler)
    }
}
