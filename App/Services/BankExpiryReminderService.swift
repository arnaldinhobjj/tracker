import BankKit
import Foundation

/// A notification a week before a bank's access runs out (banks ask for it to be confirmed again
/// every 90 days), so there's time to reconnect before payments stop coming in. One per connected
/// bank, removed when the bank is reconnected or disconnected, or the warning is switched off.
/// Worked out on this iPhone; nothing is sent anywhere.
@MainActor
final class BankExpiryReminderService {
    nonisolated static let notificationPrefix = "app.dayledger.bank-expiry."
    nonisolated static let daysBefore = 7
    nonisolated static let hour = 10

    /// The running app's instance (set by `start(in:)`), for the bank list in Settings.
    static var current: BankExpiryReminderService?

    let settings: BankExpiryReminderSettings
    private let bank: BankService
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    private let now: () -> Date

    init(bank: BankService, defaults: UserDefaults, scheduler: NotificationScheduling, calendar: Calendar = .current,
         now: @escaping () -> Date = Date.init) {
        settings = BankExpiryReminderSettings(defaults: defaults)
        self.bank = bank
        self.scheduler = scheduler
        self.calendar = calendar
        self.now = now
    }

    /// Creates the running app's instance. It looks at the connected banks again after every bank
    /// sync (keeping whatever else listens to it), and whenever the bank list changes.
    static func start(in environment: AppEnvironment) {
        let service = BankExpiryReminderService(bank: environment.bankService, defaults: environment.defaults,
                                                scheduler: environment.notificationScheduler)
        current = service
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [service] in
            synced?()
            Task { await service.update() }
        }
    }

    nonisolated static func notificationID(connectionID: String) -> String { notificationPrefix + connectionID }

    /// Whether warnings will arrive: switched on, and notifications allowed. (On by default, but
    /// nothing is scheduled until notifications have been allowed.) Never brings up the system's
    /// permission prompt: once it has been answered, asking again only reports the answer.
    func isOn() async -> Bool {
        guard settings.isEnabled, !(await scheduler.permissionIsUndecided()) else { return false }
        return await scheduler.requestAuthorization()
    }

    /// Turns the warning on (asking for permission first) or off. Returns whether it's on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard enabled else {
            settings.isEnabled = false
            cancelAll()
            return false
        }
        guard await scheduler.requestAuthorization() else {
            settings.isEnabled = false
            cancelAll()
            return false
        }
        settings.isEnabled = true
        await update()
        return settings.isEnabled
    }

    /// Schedules a warning for each connected bank whose access is still to run out, and removes
    /// the warnings of banks that have gone or been reconnected. Never brings up the system's
    /// permission prompt: that only happens when the switch is turned on by hand.
    func update() async {
        // Read before anything is removed: a warning that was scheduled and has had its time was shown.
        let previouslyScheduled = settings.scheduled
        let wanted = wantedPlans()
        var scheduled = settings.scheduled
        let unwanted = scheduled.filter { wanted[$0.key] == nil }
        for id in unwanted.keys {
            // Also when its time has passed: quiet hours may be holding it back, and removing one
            // that has been shown does nothing (it stays in Notification Centre).
            scheduler.cancel(id: id)
            scheduled[id] = nil
        }
        if !unwanted.isEmpty { settings.scheduled = scheduled }
        await sendLateWarnings(previouslyScheduled: previouslyScheduled)
        guard wanted.contains(where: { scheduled[$0.key] != $0.value.fireDate }) else { return }
        guard !(await scheduler.permissionIsUndecided()), await scheduler.requestAuthorization() else { return }
        for (id, plan) in wanted where settings.scheduled[id] != plan.fireDate {
            await scheduler.schedule(id: id, title: plan.title, body: plan.body, at: plan.fireDate)
            settings.scheduled[id] = plan.fireDate
        }
        // Switched off, or a bank disconnected, while the scheduler was busy.
        let stillWanted = wantedPlans()
        for id in settings.scheduled.keys where stillWanted[id] == nil {
            scheduler.cancel(id: id)
            settings.scheduled[id] = nil
        }
    }

    /// A bank found with less than a week left whose warning was never scheduled for that date (the
    /// app updated late, or TrueLayer's real end date is sooner than the estimate) gets it straight
    /// away, once for that date, instead of only the countdown in Settings.
    private func sendLateWarnings(previouslyScheduled: [String: Date]) async {
        guard settings.isEnabled else { return }
        var late: [(id: String, plan: BankExpiryReminderPlan)] = []
        for connection in bank.connections() {
            let id = Self.notificationID(connectionID: connection.id)
            guard let plan = BankExpiryReminderPlan.late(for: connection, now: now(), calendar: calendar),
                  previouslyScheduled[id] != plan.fireDate, settings.lateSent[id] != plan.fireDate else { continue }
            late.append((id, plan))
        }
        guard !late.isEmpty, !(await scheduler.permissionIsUndecided()), await scheduler.requestAuthorization() else { return }
        for (id, plan) in late {
            await scheduler.deliver(id: id, title: plan.title, body: plan.body)
            settings.lateSent[id] = plan.fireDate
        }
    }

    /// Removes every warning (switched off).
    func cancelAll() {
        let scheduled = settings.scheduled
        guard !scheduled.isEmpty else { return }
        for id in scheduled.keys { scheduler.cancel(id: id) }
        settings.scheduled = [:]
    }

    private func wantedPlans() -> [String: BankExpiryReminderPlan] {
        guard settings.isEnabled else { return [:] }
        var wanted: [String: BankExpiryReminderPlan] = [:]
        for connection in bank.connections() {
            if let plan = BankExpiryReminderPlan.make(for: connection, now: now(), calendar: calendar) {
                wanted[Self.notificationID(connectionID: connection.id)] = plan
            }
        }
        return wanted
    }
}

/// The warning's own switch, and what is scheduled now. On unless the user turns it off. Kept in
/// the app's defaults under its own keys, on this device only.
@MainActor
final class BankExpiryReminderSettings {
    nonisolated static let enabledKey = "bankExpiryReminder.enabled"
    nonisolated static let scheduledKey = "bankExpiryReminder.scheduled"
    nonisolated static let lateSentKey = "bankExpiryReminder.lateSent"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    /// Notification ID to when it is shown, so a warning can be removed after a relaunch.
    var scheduled: [String: Date] {
        get {
            let stored = defaults.dictionary(forKey: Self.scheduledKey) as? [String: Double] ?? [:]
            return stored.mapValues { Date(timeIntervalSince1970: $0) }
        }
        set { defaults.set(newValue.mapValues(\.timeIntervalSince1970), forKey: Self.scheduledKey) }
    }

    /// Notification ID to the warning date of a warning sent straight away (see `late(for:)`), so
    /// it's sent once for that date.
    var lateSent: [String: Date] {
        get {
            let stored = defaults.dictionary(forKey: Self.lateSentKey) as? [String: Double] ?? [:]
            return stored.mapValues { Date(timeIntervalSince1970: $0) }
        }
        set { defaults.set(newValue.mapValues(\.timeIntervalSince1970), forKey: Self.lateSentKey) }
    }
}

struct BankExpiryReminderPlan: Equatable {
    let fireDate: Date
    let title: String
    let body: String

    /// 10:00 a week before access to `connection` runs out, if that's still to come and the bank
    /// isn't already waiting to be reconnected.
    static func make(for connection: BankConnection, now: Date, calendar: Calendar = .current) -> BankExpiryReminderPlan? {
        guard !connection.needsReconnect else { return nil }
        let expires = connection.accessExpiresAt(calendar: calendar)
        guard let weekBefore = calendar.date(byAdding: .day, value: -BankExpiryReminderService.daysBefore, to: calendar.startOfDay(for: expires)),
              let fire = calendar.date(bySettingHour: BankExpiryReminderService.hour, minute: 0, second: 0, of: weekBefore),
              fire > now else { return nil }
        return BankExpiryReminderPlan(
            fireDate: fire,
            title: String(localized: "\(connection.providerName) access ends in a week"),
            body: body(connection, expires: expires, calendar: calendar)
        )
    }

    /// The warning to send now when its time (10:00 a week before) has already passed but access
    /// hasn't run out yet. `fireDate` is the time it should have come, which identifies it.
    static func late(for connection: BankConnection, now: Date, calendar: Calendar = .current) -> BankExpiryReminderPlan? {
        guard !connection.needsReconnect else { return nil }
        let expires = connection.accessExpiresAt(calendar: calendar)
        guard let weekBefore = calendar.date(byAdding: .day, value: -BankExpiryReminderService.daysBefore, to: calendar.startOfDay(for: expires)),
              let fire = calendar.date(bySettingHour: BankExpiryReminderService.hour, minute: 0, second: 0, of: weekBefore),
              fire <= now, connection.daysUntilAccessExpires(now: now, calendar: calendar) >= 0 else { return nil }
        let daysLeft = connection.daysUntilAccessExpires(now: now, calendar: calendar)
        return BankExpiryReminderPlan(
            fireDate: fire,
            title: String(localized: "\(connection.providerName): \(BankAccessCountdown.text(daysLeft: daysLeft))"),
            body: body(connection, expires: expires, calendar: calendar)
        )
    }

    private static func body(_ connection: BankConnection, expires: Date, calendar: Calendar) -> String {
        let day = expires.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide))
        return String(localized: "DayLedger's access to \(connection.providerName) runs out on \(day). Reconnect it in Settings to keep your payments coming in.")
    }
}

/// The countdown under each bank in Settings.
enum BankAccessCountdown {
    /// From this many days left, the countdown is highlighted and "Reconnect" is offered.
    static let soonDays = BankExpiryReminderService.daysBefore

    /// Days left for `connection`, or nil when there is nothing to count down: it already needs
    /// reconnecting, or the end date has passed (the bank says when access has really gone).
    static func daysLeft(for connection: BankConnection, now: Date, calendar: Calendar = .current) -> Int? {
        guard !connection.needsReconnect else { return nil }
        let days = connection.daysUntilAccessExpires(now: now, calendar: calendar)
        return days >= 0 ? days : nil
    }

    static func isSoon(daysLeft: Int) -> Bool { daysLeft <= soonDays }

    static func text(daysLeft: Int) -> String {
        switch daysLeft {
        case ...0: return String(localized: "Access expires today")
        case 1: return String(localized: "Access expires tomorrow")
        default: return String(localized: "Access expires in \(daysLeft) days")
        }
    }
}
