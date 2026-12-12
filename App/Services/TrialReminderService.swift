import AccountKit
import Foundation

/// A notification two days before a free trial turns into a paid subscription (day 5 of the
/// one-week trial), so there's time to cancel. Removed when the trial is cancelled, has ended,
/// or the reminder is switched off. Worked out on this iPhone; nothing is sent anywhere.
@MainActor
final class TrialReminderService {
    nonisolated static let notificationID = "app.dayledger.trial-ending"
    nonisolated static let daysBefore = 2

    let settings: TrialReminderSettings
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    private let now: () -> Date
    /// What's scheduled now, as far as this launch knows.
    private var scheduled: TrialReminderPlan?
    /// The last entitlement seen, so switching the reminder back on can schedule it straight away.
    private var lastEntitlement: Entitlement?
    /// The newest entitlement still to be acted on, and the task working through them in order.
    private var pending: Entitlement?
    private var hasPending = false
    private(set) var worker: Task<Void, Never>?

    init(defaults: UserDefaults, scheduler: NotificationScheduling, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        settings = TrialReminderSettings(defaults: defaults)
        self.scheduler = scheduler
        self.calendar = calendar
        self.now = now
    }

    var isEnabled: Bool { settings.isEnabled }

    /// The subscription changed. Changes are applied one after another, the newest winning, so a
    /// cancel can't overtake the schedule that came before it.
    func entitlementChanged(_ entitlement: Entitlement) {
        lastEntitlement = entitlement
        pending = entitlement
        hasPending = true
        guard worker == nil else { return }
        worker = Task { [weak self] in
            guard let self else { return }
            while self.hasPending {
                self.hasPending = false
                if let entitlement = self.pending { await self.update(for: entitlement) }
            }
            self.worker = nil
        }
    }

    /// Schedules the reminder when `entitlement` is a trial that will convert, and removes it otherwise.
    func update(for entitlement: Entitlement, now: Date? = nil) async {
        lastEntitlement = entitlement
        guard settings.isEnabled,
              let plan = TrialReminderPlan.make(for: entitlement, now: now ?? self.now(), calendar: calendar) else {
            return cancel()
        }
        guard plan != scheduled else { return }
        guard await scheduler.requestAuthorization() else { return cancel() }
        await scheduler.schedule(id: Self.notificationID, title: plan.title, body: plan.body, at: plan.fireDate)
        scheduled = plan
        // Signed out or switched off while the permission prompt was up.
        if !settings.isEnabled || lastEntitlement != entitlement { cancel() }
    }

    /// Turns the reminder on or off. Returns whether it's on.
    @discardableResult
    func setEnabled(_ enabled: Bool, now: Date? = nil) async -> Bool {
        settings.isEnabled = enabled
        if !enabled {
            cancel()
        } else if let lastEntitlement {
            await update(for: lastEntitlement, now: now)
        }
        return enabled
    }

    /// Removes the reminder (trial cancelled or over, signed out, switched off). Also when it was
    /// scheduled before the app last started.
    func cancel() {
        scheduler.cancel(id: Self.notificationID)
        scheduled = nil
    }

    /// Signed out: the reminder belonged to the previous account.
    func forget() {
        lastEntitlement = nil
        pending = nil
        hasPending = false
        cancel()
    }
}

/// The trial reminder's own switch. On unless the user turns it off.
@MainActor
final class TrialReminderSettings {
    nonisolated static let enabledKey = "trialReminder.enabled"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }
}

struct TrialReminderPlan: Equatable {
    let fireDate: Date
    let title: String
    let body: String

    /// Two days before the trial converts, if `entitlement` is a running trial that renews and
    /// that moment is still to come.
    static func make(for entitlement: Entitlement, now: Date, calendar: Calendar = .current) -> TrialReminderPlan? {
        guard entitlement.isTrial || entitlement.status == .trial,
              entitlement.isEntitled(now: now),
              // Cancelled trials don't convert. Nil means the server didn't say: assume it renews.
              entitlement.autoRenew != false,
              let converts = entitlement.expiresAt,
              let fire = calendar.date(byAdding: .day, value: -TrialReminderService.daysBefore, to: converts),
              fire > now else { return nil }
        let day = converts.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide))
        return TrialReminderPlan(
            fireDate: fire,
            title: String(localized: "Your free trial ends in \(TrialReminderService.daysBefore) days"),
            body: String(localized: "DayLedger Pro becomes a paid subscription on \(day). To avoid being charged, cancel before then in your App Store subscriptions.")
        )
    }
}
