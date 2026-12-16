import Foundation
import SharedModels
import UserNotifications

/// When the daily summary is next shown, and what it says.
struct DailySummaryPlan: Equatable {
    let fireDate: Date
    let body: String

    /// Today at the chosen time with today's spending so far (the latest bank update), or, once
    /// that time has passed, tomorrow at the same time with a general line (rescheduled with real
    /// figures when the app next updates, in the foreground or a background refresh). Nil without
    /// a bank connection: there would be nothing to summarise.
    static func make(snapshot: WidgetSnapshot?, now: Date, minutesAfterMidnight: Int, calendar: Calendar = .current) -> DailySummaryPlan? {
        guard let snapshot, snapshot.hasBankConnection else { return nil }
        let minutes = min(max(minutesAfterMidnight, 0), 24 * 60 - 1)
        let today = calendar.startOfDay(for: now)
        guard let fireToday = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: today) else { return nil }
        if fireToday > now {
            var body = SpendingAnswer(snapshot: snapshot, now: now, calendar: calendar).text
            if let comparison = typicalDayComparison(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + comparison
            }
            if let biggest = biggestToday(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + biggest
            }
            if let againstYesterday = againstYesterday(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + againstYesterday
            }
            if let yesterday = yesterdayTotal(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + yesterday
            }
            if let week = weekSoFar(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + week
            }
            if let month = monthSoFar(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + month
            }
            if let share = shareOfMonth(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + share
            }
            if let perDay = perDayThisMonth(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + perDay
            }
            if let due = dueTomorrow(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + due
            }
            if let budgets = budgetsLeftPerDay(snapshot: snapshot, now: now, calendar: calendar) {
                body += " " + budgets
            }
            return DailySummaryPlan(fireDate: fireToday, body: body)
        }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let fireTomorrow = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: tomorrow) else { return nil }
        return DailySummaryPlan(fireDate: fireTomorrow, body: String(localized: "Tap to see what you spent today."))
    }

    /// "£4.00 more than a typical day." Nil without a typical day worked out today.
    static func typicalDayComparison(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now),
              let typical = days.typicalDayMinor, typical > 0 else { return nil }
        let today = max(0, snapshot.displayed(at: now, calendar: calendar).totalSpentMinor)
        let difference = today - typical
        if abs(difference) < 100 { return String(localized: "About a typical day.") }
        let amount = MoneyFormatting.string(minorUnits: abs(difference), currencyCode: snapshot.currency)
        return difference > 0 ? String(localized: "\(amount) more than a typical day.")
                              : String(localized: "\(amount) less than a typical day.")
    }
}

extension DailySummaryPlan {
    /// "Biggest: Currys (£60.00)." Only with more than one purchase today, worked out today.
    static func biggestToday(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard snapshot.transactionCount > 1, let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now),
              let merchant = days.biggestTodayMerchant, let amount = days.biggestTodayMinor, amount > 0 else { return nil }
        return String(localized: "Biggest: \(merchant) (\(MoneyFormatting.string(minorUnits: amount, currencyCode: snapshot.currency))).")
    }

    /// "£4.00 more than yesterday." Nil without yesterday's figure worked out today, or when
    /// either day had nothing to compare (or they're within £1).
    static func againstYesterday(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now),
              let yesterday = days.yesterdayMinor, yesterday > 0 else { return nil }
        let today = max(0, snapshot.displayed(at: now, calendar: calendar).totalSpentMinor)
        guard today > 0, let change = SpendingInsights.changeMinor(current: today, previous: yesterday) else { return nil }
        let amount = MoneyFormatting.string(minorUnits: abs(change), currencyCode: snapshot.currency)
        return change > 0 ? String(localized: "\(amount) more than yesterday.") : String(localized: "\(amount) less than yesterday.")
    }

    /// "Yesterday: £14.00." Nil without yesterday's figure worked out today (history starting
    /// today, or an older snapshot).
    static func yesterdayTotal(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now),
              let yesterday = days.yesterdayMinor else { return nil }
        return String(localized: "Yesterday: \(MoneyFormatting.string(minorUnits: max(0, yesterday), currencyCode: snapshot.currency)).")
    }

    /// "£420.00 so far this month." Nil without this month's total (an older snapshot, or one
    /// from last month) or on the month's first day (it would repeat today's total).
    static func monthSoFar(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let total = snapshot.monthTotal, calendar.isDate(total.month, equalTo: now, toGranularity: .month),
              calendar.component(.day, from: now) > 1, total.spentMinor > 0 else { return nil }
        return String(localized: "\(MoneyFormatting.string(minorUnits: total.spentMinor, currencyCode: snapshot.currency)) so far this month.")
    }

    /// "Today was 12% of the month so far." Nil when `monthSoFar` would be, or with nothing
    /// spent today.
    static func shareOfMonth(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard monthSoFar(snapshot: snapshot, now: now, calendar: calendar) != nil, let total = snapshot.monthTotal else { return nil }
        let today = max(0, snapshot.displayed(at: now, calendar: calendar).totalSpentMinor)
        guard let percent = SpendingInsights.sharePercent(today, of: total.spentMinor) else { return nil }
        return String(localized: "Today was \((Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))) of the month so far.")
    }

    /// "About £14.00 a day this month." The month so far over the days so far, today included.
    /// Nil when `monthSoFar` would be.
    static func perDayThisMonth(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard monthSoFar(snapshot: snapshot, now: now, calendar: calendar) != nil, let total = snapshot.monthTotal else { return nil }
        let days = calendar.component(.day, from: now)
        let perDay = Int((Double(total.spentMinor) / Double(days)).rounded())
        return String(localized: "About \(MoneyFormatting.string(minorUnits: perDay, currencyCode: snapshot.currency)) a day this month.")
    }

    /// "Netflix (£10.99) is due tomorrow." or "3 regular payments (£40.00) are due tomorrow."
    /// Nil without payments due tomorrow in a snapshot from today.
    static func dueTomorrow(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard calendar.isDate(snapshot.day, inSameDayAs: now),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return nil }
        let due = (snapshot.upcoming ?? []).filter { calendar.isDate($0.date, inSameDayAs: tomorrow) }
        guard let first = due.first else { return nil }
        let total = MoneyFormatting.string(minorUnits: due.reduce(0) { $0 + $1.amountMinor }, currencyCode: snapshot.currency)
        return due.count == 1 ? String(localized: "\(MerchantRenames.shown(first.merchant)) (\(total)) is due tomorrow.")
                              : String(localized: "\(due.count) regular payments (\(total)) are due tomorrow.")
    }

    /// "£85.00 so far this week." Nil on the week's first day (it would repeat today's total) or
    /// without a week total worked out today.
    static func weekSoFar(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let days = snapshot.recentDays, calendar.isDate(days.day, inSameDayAs: now),
              let week = days.thisWeekMinor, week > 0 else { return nil }
        return String(localized: "\(MoneyFormatting.string(minorUnits: week, currencyCode: snapshot.currency)) so far this week.")
    }

    /// "£12.00 a day left in your budgets for the rest of the month." Counted from tomorrow (the
    /// summary comes at the end of the day). Nil without this month's budgets, on the last day, or
    /// with nothing left.
    static func budgetsLeftPerDay(snapshot: WidgetSnapshot, now: Date, calendar: Calendar = .current) -> String? {
        guard let budgets = snapshot.budgets, calendar.isDate(budgets.month, equalTo: now, toGranularity: .month),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let perDay = BudgetCalculator.leftPerDayMinor(budgets.statuses, month: SpendingInsights.month(containing: now, calendar: calendar),
                                                            now: tomorrow, calendar: calendar),
              perDay > 0 else { return nil }
        let amount = MoneyFormatting.string(minorUnits: perDay, currencyCode: snapshot.currency)
        return String(localized: "\(amount) a day left in your budgets for the rest of the month.")
    }
}

/// Schedules local notifications. A protocol so tests don't touch the system's.
@MainActor
protocol NotificationScheduling: AnyObject {
    func requestAuthorization() async -> Bool
    /// Whether the system's permission prompt is still to come (the user hasn't answered it yet).
    func permissionIsUndecided() async -> Bool
    func schedule(id: String, title: String, body: String, at date: Date) async
    /// Shows a notification now.
    func deliver(id: String, title: String, body: String) async
    func cancel(id: String)
}

extension NotificationScheduling {
    /// Schedulers that never show the system prompt (tests, sample data) have nothing to prime.
    func permissionIsUndecided() async -> Bool { false }
}

@MainActor
final class SystemNotificationScheduler: NotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
    }

    func permissionIsUndecided() async -> Bool {
        await withCheckedContinuation { continuation in
            // The system calls back off the main thread. Without `@Sendable` the closure would be
            // taken as main-actor code and the app would stop there.
            center.getNotificationSettings { @Sendable settings in
                continuation.resume(returning: settings.authorizationStatus == .notDetermined)
            }
        }
    }

    func schedule(id: String, title: String, body: String, at date: Date) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = NotificationRoute.categoryIdentifier(forNotificationID: id) ?? ""
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let request = UNNotificationRequest(identifier: id, content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        center.add(request) { _ in }
    }

    func deliver(id: String, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.categoryIdentifier = NotificationRoute.categoryIdentifier(forNotificationID: id) ?? ""
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { _ in }
    }

    func cancel(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }
}

/// iOS hides an app's notifications while it's in the foreground unless asked: show them as usual,
/// so a budget alert sent during a refresh in the app isn't silently used up. Also registers the
/// notifications' buttons and passes taps on to `NotificationRouter`.
final class ForegroundNotificationPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotificationPresenter()

    static let foregroundOptions: UNNotificationPresentationOptions = [.banner, .list, .sound]

    override init() {
        super.init()
        UNUserNotificationCenter.current().setNotificationCategories(NotificationRoute.categories)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        Self.foregroundOptions
    }

    /// A notification, or one of its buttons, was tapped: open the screen it's about.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        Task { @MainActor in
            NotificationRouter.shared.handle(notificationID: id, actionIdentifier: action)
        }
        completionHandler()
    }
}

/// Settings → Notifications → Daily summary: one notification a day, at a time the user picks,
/// saying what they've spent. Made on this iPhone from its own data; nothing is sent anywhere.
@MainActor
final class DailySummaryService {
    static let notificationID = "app.dayledger.daily-summary"

    private let settings: AppSettings
    private let scheduler: NotificationScheduling
    private let snapshot: @MainActor () -> WidgetSnapshot?
    private var scheduled: DailySummaryPlan?

    init(settings: AppSettings, scheduler: NotificationScheduling, snapshot: @escaping @MainActor () -> WidgetSnapshot?) {
        self.settings = settings
        self.scheduler = scheduler
        self.snapshot = snapshot
    }

    /// Turns the summary on (asking for permission first) or off. Returns whether it is on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled {
            guard await scheduler.requestAuthorization() else {
                settings.dailySummaryEnabled = false
                await update()
                return false
            }
        }
        settings.dailySummaryEnabled = enabled
        await update()
        return enabled
    }

    /// Brings the scheduled notification in line with the latest figures and settings. Cheap when
    /// nothing changed.
    func update(now: Date = Date()) async {
        guard settings.dailySummaryEnabled,
              let plan = DailySummaryPlan.make(snapshot: snapshot(), now: now, minutesAfterMidnight: settings.dailySummaryMinutes) else {
            if scheduled != nil || !settings.dailySummaryEnabled {
                scheduler.cancel(id: Self.notificationID)
            }
            scheduled = nil
            return
        }
        guard plan != scheduled else { return }
        scheduled = plan
        await scheduler.schedule(id: Self.notificationID, title: String(localized: "Today's spending"), body: plan.body, at: plan.fireDate)
    }
}
