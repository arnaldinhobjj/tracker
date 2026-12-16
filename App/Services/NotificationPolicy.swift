import Foundation

/// A stretch of each day in which DayLedger holds its alerts back, as minutes after midnight.
/// It may run over midnight (22:00 to 07:00). The same start and end means no quiet time at all.
struct QuietHours: Equatable, Sendable {
    let startMinutes: Int
    let endMinutes: Int

    init(startMinutes: Int, endMinutes: Int) {
        self.startMinutes = Self.clamped(startMinutes)
        self.endMinutes = Self.clamped(endMinutes)
    }

    static func clamped(_ minutes: Int) -> Int { min(max(minutes, 0), 24 * 60 - 1) }

    /// Whether `date` falls inside quiet hours. The start is inside, the end is not.
    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard startMinutes != endMinutes else { return false }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if startMinutes < endMinutes { return minutes >= startMinutes && minutes < endMinutes }
        return minutes >= startMinutes || minutes < endMinutes
    }

    /// The first moment after `date` at which quiet hours end.
    func end(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: date, matching: DateComponents(hour: endMinutes / 60, minute: endMinutes % 60, second: 0),
                          matchingPolicy: .nextTime) ?? date
    }
}

/// The rules every notification passes through before it reaches the system: quiet hours and the
/// weekly cap on alerts. Pure, so it can be tested without the system's notification centre.
struct NotificationPolicy: Equatable, Sendable {
    /// What a notification is, which decides the rules it follows.
    enum Kind: Equatable, Sendable {
        /// The daily and weekly summaries. They arrive at the time the user chose, whatever the
        /// quiet hours, and never count towards the cap.
        case summary
        /// A reminder about something with a date: one regular payment, a bank connection about
        /// to expire, a free trial about to end, a refund still not back. Waits for quiet hours to end, but doesn't count
        /// towards the cap.
        case reminder
        /// Budget, spending pace, low balance and large-payment alerts, which DayLedger sends on its own. They wait for quiet
        /// hours to end and count towards the cap.
        case alert
    }

    /// The window the cap counts over.
    static let capWindow: TimeInterval = 7 * 24 * 60 * 60

    /// Nil when quiet hours are off.
    var quietHours: QuietHours?
    /// The most alerts in any seven days. Nil for no limit.
    var weeklyAlertCap: Int?

    static func kind(ofNotificationID id: String) -> Kind {
        if id == NotificationRoute.dailySummaryID || id == NotificationRoute.weeklySummaryID { return .summary }
        if id.hasPrefix(NotificationRoute.renewalPrefix) { return .reminder }
        if id.hasPrefix(BankExpiryReminderService.notificationPrefix) { return .reminder }
        if id.hasPrefix(RefundTrackerService.notificationPrefix) { return .reminder }
        // Scheduled days ahead: as an alert it would hold a cap slot until it fires.
        if id == TrialReminderService.notificationID { return .reminder }
        if id.hasPrefix(PaceAlertService.notificationPrefix) { return .alert }
        if id.hasPrefix(LowBalanceAlertService.notificationPrefix) { return .alert }
        if id.hasPrefix(SubscriptionChangeAlertService.notificationPrefix) { return .alert }
        return .alert
    }

    /// When a notification wanted at `date` is shown: `date` itself, or the end of quiet hours
    /// when it falls inside them.
    func deliveryDate(for date: Date, calendar: Calendar = .current) -> Date {
        guard let quietHours, quietHours.contains(date, calendar: calendar) else { return date }
        return quietHours.end(after: date, calendar: calendar)
    }

    /// Whether an alert shown at `date` fits under the cap, given the alerts already sent or
    /// waiting (`log`: notification ID to when it is shown). Sending the same alert again takes
    /// its old place rather than a new one.
    func allowsAlert(id: String, at date: Date, log: [String: Date]) -> Bool {
        guard let weeklyAlertCap else { return true }
        let windowStart = date.addingTimeInterval(-Self.capWindow)
        let counted = log.filter { $0.key != id && $0.value > windowStart }.count
        return counted < weeklyAlertCap
    }

    /// `log` without the alerts that are too old to count any more.
    static func pruned(_ log: [String: Date], now: Date) -> [String: Date] {
        log.filter { $0.value > now.addingTimeInterval(-capWindow) }
    }
}

/// Settings → Notifications: the choices that belong to this feature (when the weekly summary
/// comes, quiet hours, the weekly cap). Kept in the app's defaults under their own keys, on this
/// device only, and removed with everything else by "Delete all my data". Nothing is cached, so
/// every reader sees the latest values.
struct NotificationPreferences {
    let defaults: UserDefaults

    enum Keys {
        static let weeklySummaryWeekday = "notifications.weeklySummaryWeekday"
        static let weeklySummaryMinutes = "notifications.weeklySummaryMinutes"
        static let quietHoursEnabled = "notifications.quietHoursEnabled"
        static let quietHoursStart = "notifications.quietHoursStart"
        static let quietHoursEnd = "notifications.quietHoursEnd"
        static let weeklyAlertCap = "notifications.weeklyAlertCap"
        static let alertLog = "notifications.alertLog"
    }

    /// The caps offered in Settings. 0 means no limit.
    static let alertCapChoices = [0, 3, 5, 10]
    static let defaultQuietStartMinutes = 22 * 60
    static let defaultQuietEndMinutes = 7 * 60

    /// The day the weekly summary comes, as `Calendar`'s weekday (1 is Sunday). Sunday at first.
    var weeklySummaryWeekday: Int {
        get {
            let stored = defaults.object(forKey: Keys.weeklySummaryWeekday) as? Int ?? WeeklySummaryPlan.weekday
            return (1...7).contains(stored) ? stored : WeeklySummaryPlan.weekday
        }
        nonmutating set { defaults.set(newValue, forKey: Keys.weeklySummaryWeekday) }
    }

    /// The time the weekly summary comes, in minutes after midnight. 18:00 at first.
    var weeklySummaryMinutes: Int {
        get { QuietHours.clamped(defaults.object(forKey: Keys.weeklySummaryMinutes) as? Int ?? WeeklySummaryPlan.hour * 60) }
        nonmutating set { defaults.set(QuietHours.clamped(newValue), forKey: Keys.weeklySummaryMinutes) }
    }

    /// Off at first.
    var quietHoursEnabled: Bool {
        get { defaults.bool(forKey: Keys.quietHoursEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Keys.quietHoursEnabled) }
    }

    /// 22:00 at first.
    var quietHoursStartMinutes: Int {
        get { QuietHours.clamped(defaults.object(forKey: Keys.quietHoursStart) as? Int ?? Self.defaultQuietStartMinutes) }
        nonmutating set { defaults.set(QuietHours.clamped(newValue), forKey: Keys.quietHoursStart) }
    }

    /// 07:00 at first.
    var quietHoursEndMinutes: Int {
        get { QuietHours.clamped(defaults.object(forKey: Keys.quietHoursEnd) as? Int ?? Self.defaultQuietEndMinutes) }
        nonmutating set { defaults.set(QuietHours.clamped(newValue), forKey: Keys.quietHoursEnd) }
    }

    /// The most budget and large-payment alerts in any seven days. 0 (at first) means no limit.
    var weeklyAlertCap: Int {
        get { max(0, defaults.integer(forKey: Keys.weeklyAlertCap)) }
        nonmutating set { defaults.set(max(0, newValue), forKey: Keys.weeklyAlertCap) }
    }

    /// Alerts sent or waiting in the last seven days: notification ID to when it is shown.
    var alertLog: [String: Date] {
        get {
            let stored = defaults.dictionary(forKey: Keys.alertLog) as? [String: Double] ?? [:]
            return stored.mapValues { Date(timeIntervalSince1970: $0) }
        }
        nonmutating set { defaults.set(newValue.mapValues(\.timeIntervalSince1970), forKey: Keys.alertLog) }
    }

    /// The quiet hours as chosen, whether or not they are switched on.
    var chosenQuietHours: QuietHours {
        QuietHours(startMinutes: quietHoursStartMinutes, endMinutes: quietHoursEndMinutes)
    }

    /// The rules as they stand now.
    var policy: NotificationPolicy {
        NotificationPolicy(quietHours: quietHoursEnabled ? chosenQuietHours : nil,
                           weeklyAlertCap: weeklyAlertCap > 0 ? weeklyAlertCap : nil)
    }
}

/// Puts `NotificationPolicy` between the app's notification services and the scheduler that
/// reaches the system. The services keep asking for what they always did; quiet hours and the
/// cap are applied here, in one place.
@MainActor
final class PolicyNotificationScheduler: NotificationScheduling {
    /// A notification still to be shown, as it was asked for (before quiet hours moved it).
    private struct Pending {
        let title: String
        let body: String
        let wanted: Date
    }

    private let base: NotificationScheduling
    private let preferences: NotificationPreferences
    private let calendar: Calendar
    private let now: () -> Date
    /// Reminders and held alerts still to be shown, so a change to quiet hours can move them.
    /// Kept in memory only (they hold merchants and amounts): after a relaunch a waiting alert
    /// keeps the time it was given.
    private var pending: [String: Pending] = [:]
    /// Alerts handed to the system for later (held by quiet hours) and not yet shown. Also in
    /// the alert log, which is how they are found again after a relaunch.
    private var heldAlertIDs: Set<String>

    init(base: NotificationScheduling, preferences: NotificationPreferences, calendar: Calendar = .current,
         now: @escaping () -> Date = { Date() }) {
        self.base = base
        self.preferences = preferences
        self.calendar = calendar
        self.now = now
        let start = now()
        heldAlertIDs = Set(preferences.alertLog.filter { $0.value > start }.keys)
    }

    func requestAuthorization() async -> Bool { await base.requestAuthorization() }

    func permissionIsUndecided() async -> Bool { await base.permissionIsUndecided() }

    func schedule(id: String, title: String, body: String, at date: Date) async {
        tidyHeldAlerts()
        switch NotificationPolicy.kind(ofNotificationID: id) {
        case .summary:
            await base.schedule(id: id, title: title, body: body, at: date)
        case .reminder:
            pending[id] = Pending(title: title, body: body, wanted: date)
            await base.schedule(id: id, title: title, body: body, at: preferences.policy.deliveryDate(for: date, calendar: calendar))
        case .alert:
            guard let shown = admitAlert(id: id, wantedAt: date) else { return }
            hold(id: id, title: title, body: body, wanted: date)
            await base.schedule(id: id, title: title, body: body, at: shown)
        }
    }

    func deliver(id: String, title: String, body: String) async {
        tidyHeldAlerts()
        let now = now()
        let shown: Date
        switch NotificationPolicy.kind(ofNotificationID: id) {
        case .summary:
            shown = now
        case .reminder:
            shown = preferences.policy.deliveryDate(for: now, calendar: calendar)
        case .alert:
            guard let admitted = admitAlert(id: id, wantedAt: now) else { return }
            shown = admitted
            if shown > now { hold(id: id, title: title, body: body, wanted: now) }
        }
        if shown > now {
            // Held back by quiet hours: shown when they end.
            await base.schedule(id: id, title: title, body: body, at: shown)
        } else {
            await base.deliver(id: id, title: title, body: body)
        }
    }

    func cancel(id: String) {
        tidyHeldAlerts()
        pending[id] = nil
        heldAlertIDs.remove(id)
        // An alert cancelled before it was shown gives its place under the cap back.
        var log = preferences.alertLog
        if let shown = log[id], shown > now() {
            log[id] = nil
            preferences.alertLog = log
        }
        base.cancel(id: id)
    }

    /// Removes the alerts that are waiting for quiet hours to end and whose ID starts with
    /// `prefix`: the user has turned that kind of alert off, so it must not appear later.
    /// IDs starting with `excludedPrefix` are kept: they belong to another switch.
    func cancelHeldAlerts(withPrefix prefix: String, excluding excludedPrefix: String? = nil) {
        tidyHeldAlerts()
        for id in heldAlertIDs where id.hasPrefix(prefix) && !(excludedPrefix.map(id.hasPrefix) ?? false) { cancel(id: id) }
    }

    /// Quiet hours changed: move what is still waiting (reminders, and alerts held since this
    /// launch) to where it belongs now.
    func preferencesChanged() async {
        tidyHeldAlerts()
        let now = now()
        let policy = preferences.policy
        var log = preferences.alertLog
        for (id, item) in pending {
            let isAlert = heldAlertIDs.contains(id)
            // A reminder whose time has passed has been shown; a held alert is still owed.
            guard isAlert || item.wanted > now else {
                pending[id] = nil
                continue
            }
            let shown = policy.deliveryDate(for: max(item.wanted, now), calendar: calendar)
            if shown > now {
                await base.schedule(id: id, title: item.title, body: item.body, at: shown)
            } else {
                // No longer inside quiet hours: shown now, in place of the one that was waiting.
                await base.deliver(id: id, title: item.title, body: item.body)
                pending[id] = nil
                heldAlertIDs.remove(id)
            }
            if isAlert { log[id] = shown }
        }
        preferences.alertLog = log
    }

    /// When the alert is shown, having taken its place under the cap; nil when the cap is used up.
    private func admitAlert(id: String, wantedAt date: Date) -> Date? {
        let policy = preferences.policy
        let shown = policy.deliveryDate(for: date, calendar: calendar)
        var log = NotificationPolicy.pruned(preferences.alertLog, now: now())
        defer { preferences.alertLog = log }
        guard policy.allowsAlert(id: id, at: shown, log: log) else { return nil }
        log[id] = shown
        return shown
    }

    private func hold(id: String, title: String, body: String, wanted: Date) {
        heldAlertIDs.insert(id)
        pending[id] = Pending(title: title, body: body, wanted: wanted)
    }

    /// Keeps the held alerts in step with the alert log. One that has been shown is forgotten.
    /// One whose log entry has gone is cancelled: the log goes when the preferences are wiped
    /// ("Delete all my data", or a different account signing in), and an alert with the previous
    /// figures must not appear after that. Both wipes cancel the summaries straight afterwards,
    /// which comes through here.
    private func tidyHeldAlerts() {
        guard !heldAlertIDs.isEmpty else { return }
        let now = now()
        let log = preferences.alertLog
        for id in heldAlertIDs {
            if let shown = log[id] {
                guard shown <= now else { continue }
            } else {
                base.cancel(id: id)
            }
            heldAlertIDs.remove(id)
            pending[id] = nil
        }
    }
}

extension NotificationPolicy {
    /// The scheduler the app's notification services use: `base` with the user's quiet hours and
    /// cap applied. Sample data's silent scheduler is returned as it is (it shows nothing, so
    /// there is nothing to hold back or count).
    @MainActor
    static func scheduler(over base: NotificationScheduling, defaults: UserDefaults) -> NotificationScheduling {
        if base is SilentNotificationScheduler { return base }
        return PolicyNotificationScheduler(base: base, preferences: NotificationPreferences(defaults: defaults))
    }
}

/// The short screen shown before the system's own permission prompt, which can only be shown
/// once: it is worth saying first what the notifications are for.
enum NotificationPrimer {
    /// Shown only while the system prompt is still to come. Once the user has answered it (either
    /// way) the primer would lead nowhere.
    static func shouldShow(enabling: Bool, permissionIsUndecided: Bool) -> Bool {
        enabling && permissionIsUndecided
    }
}
