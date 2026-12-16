import Foundation
import SharedModels

/// "Remind me the day before" on a regular payment: a notification at 18:00 the day before it's
/// expected, so there's time to cancel a subscription or move money. Worked out on this iPhone;
/// nothing is sent anywhere.
@MainActor
final class RenewalReminderService {
    nonisolated static let hour = 18
    static let historyDays = 400

    private let settings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    /// Notification id → fire date and body, of what's scheduled now.
    private var scheduled: [String: RenewalReminderPlan] = [:]

    init(settings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, calendar: Calendar = .current) {
        self.settings = settings
        self.repository = repository
        self.scheduler = scheduler
        self.calendar = calendar
    }

    func isOn(for payment: RecurringPayment) -> Bool { settings.renewalReminders.contains(payment.id) }

    /// Turns the reminder for one payment on (asking for permission first) or off. Returns whether it's on.
    @discardableResult
    func setReminder(_ on: Bool, for payment: RecurringPayment, now: Date = Date()) async -> Bool {
        if on {
            guard await scheduler.requestAuthorization() else { return false }
            settings.renewalReminders.insert(payment.id)
        } else {
            settings.renewalReminders.remove(payment.id)
            // Also when it was scheduled before the app last started.
            scheduler.cancel(id: Self.notificationID(payment))
        }
        await update(now: now)
        return on
    }

    /// Removes every reminder (before all data is deleted).
    func cancelAll() {
        for id in settings.renewalReminders {
            scheduler.cancel(id: Self.notificationID(id: id))
        }
        for id in scheduled.keys { scheduler.cancel(id: id) }
        scheduled = [:]
    }

    /// Schedules a reminder for each chosen payment's next date, and removes the others.
    func update(now: Date = Date()) async {
        var wanted: [String: RenewalReminderPlan] = [:]
        let chosen = settings.renewalReminders.subtracting(settings.hiddenRegularPayments)
        if !chosen.isEmpty, let start = calendar.date(byAdding: .day, value: -Self.historyDays, to: now) {
            let payments = RecurringPaymentDetector.detect(in: repository.transactions(from: start, to: now.addingTimeInterval(86_400)),
                                                           now: now, calendar: calendar)
            for payment in payments where chosen.contains(payment.id) {
                if let plan = RenewalReminderPlan.make(for: payment, now: now, calendar: calendar) {
                    wanted[Self.notificationID(payment)] = plan
                }
            }
        }
        for id in scheduled.keys where wanted[id] == nil {
            scheduler.cancel(id: id)
        }
        for (id, plan) in wanted where scheduled[id] != plan {
            await scheduler.schedule(id: id, title: plan.title, body: plan.body, at: plan.fireDate)
        }
        scheduled = wanted
    }

    nonisolated static func notificationID(_ payment: RecurringPayment) -> String { notificationID(id: payment.id) }
    nonisolated static func notificationID(id: String) -> String { NotificationRoute.renewalPrefix + id }
}

struct RenewalReminderPlan: Equatable {
    let fireDate: Date
    let title: String
    let body: String

    /// 18:00 the day before the payment is expected, if that's still to come.
    static func make(for payment: RecurringPayment, now: Date, calendar: Calendar = .current) -> RenewalReminderPlan? {
        guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: payment.nextExpected)),
              let fire = calendar.date(bySettingHour: RenewalReminderService.hour, minute: 0, second: 0, of: dayBefore),
              fire > now else { return nil }
        let amount = MoneyFormatting.string(minorUnits: payment.amountMinor)
        return RenewalReminderPlan(fireDate: fire, title: String(localized: "\(MerchantRenames.shown(payment.merchant)) tomorrow"),
                                   body: String(localized: "About \(amount) is expected to go to \(MerchantRenames.shown(payment.merchant)) tomorrow."))
    }
}
