import Foundation
import UIKit

/// Which come-back nudge is owed, if any. Pure, so it can be tested without a clock.
enum ComeBackNudgePlan {
    /// The two nudges: one after a week away, a last one after three weeks.
    enum Stage: Int, CaseIterable, Sendable {
        case week = 1
        case threeWeeks = 2

        /// Whole days since DayLedger was last open before this nudge is due.
        var daysAway: Int {
            switch self {
            case .week: 7
            case .threeWeeks: 21
            }
        }

        var notificationID: String {
            switch self {
            case .week: ComeBackNudgeService.weekNotificationID
            case .threeWeeks: ComeBackNudgeService.threeWeeksNotificationID
            }
        }

        var title: String {
            switch self {
            case .week: String(localized: "Your spending is ready when you are")
            case .threeWeeks: String(localized: "Still here if you need it")
            }
        }

        var body: String {
            switch self {
            case .week: String(localized: "It's been a week since you opened DayLedger. Have a look at where your money went.")
            case .threeWeeks: String(localized: "It's been three weeks since you opened DayLedger. This is the last reminder; we won't send another.")
            }
        }
    }

    static let day: TimeInterval = 24 * 60 * 60

    /// The nudge to send now, given when DayLedger was last open and how many have been sent
    /// since then (`sent`: 0, 1 or 2). At most one at a time: someone first looked at after three
    /// weeks gets the last nudge only, never both. Nil when nothing is owed, which is always the
    /// case once the three-week nudge has gone.
    static func due(lastOpened: Date, sent: Int, now: Date) -> Stage? {
        let away = now.timeIntervalSince(lastOpened)
        let reached = Stage.allCases.last { away >= TimeInterval($0.daysAway) * day }
        guard let reached, reached.rawValue > sent else { return nil }
        return reached
    }
}

/// The come-back nudges' own switch and bookkeeping, in the app's defaults under their own keys
/// (on this device only, removed with everything else by "Delete all my data").
@MainActor
final class ComeBackNudgeSettings {
    nonisolated static let enabledKey = "comeBackNudge.enabled"
    nonisolated static let lastOpenedKey = "comeBackNudge.lastOpened"
    nonisolated static let sentKey = "comeBackNudge.sent"

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// On unless the user turns it off. Nothing is shown unless notifications are allowed.
    var isEnabled: Bool {
        get { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    /// When DayLedger was last in front of the user. Nil until the first time, and after an erase.
    var lastOpened: Date? {
        get { (defaults.object(forKey: Self.lastOpenedKey) as? Double).map(Date.init(timeIntervalSince1970:)) }
        set {
            if let newValue {
                defaults.set(newValue.timeIntervalSince1970, forKey: Self.lastOpenedKey)
            } else {
                defaults.removeObject(forKey: Self.lastOpenedKey)
            }
        }
    }

    /// How many nudges have gone since DayLedger was last open (0, 1 or 2).
    var sent: Int {
        get { defaults.integer(forKey: Self.sentKey) }
        set { defaults.set(newValue, forKey: Self.sentKey) }
    }
}

/// One gentle notification after seven days without opening DayLedger and a last one after
/// twenty-one, then nothing until the app has been opened again. Worked out on this iPhone;
/// nothing is sent anywhere.
///
/// iOS gives an app no way to run at a set time, and a notification scheduled in advance would
/// take a place under the weekly alert cap for as long as it waited. So the nudge is sent when
/// iOS next runs DayLedger in the background (`BackgroundRefresh`) after the day has come. It
/// goes through the environment's scheduler like every other alert, which holds it until quiet
/// hours end and drops it when the weekly cap is used up; a dropped nudge is tried again at the
/// next background run.
@MainActor
final class ComeBackNudgeService {
    nonisolated static let weekNotificationID = "app.dayledger.comeback.week"
    nonisolated static let threeWeeksNotificationID = "app.dayledger.comeback.three-weeks"

    /// The running app's instance (the environment can be replaced). Nil in unit tests.
    private(set) static var current: ComeBackNudgeService?

    let settings: ComeBackNudgeSettings
    private let scheduler: NotificationScheduling
    private let preferences: NotificationPreferences
    private let now: () -> Date
    private var observers: [NSObjectProtocol] = []

    init(defaults: UserDefaults, scheduler: NotificationScheduling, now: @escaping () -> Date = Date.init) {
        settings = ComeBackNudgeSettings(defaults: defaults)
        preferences = NotificationPreferences(defaults: defaults)
        self.scheduler = scheduler
        self.now = now
    }

    var isEnabled: Bool { settings.isEnabled }

    /// DayLedger is in front of the user: the count of days away starts again, and a nudge that
    /// is still waiting for quiet hours to end is no longer wanted.
    func appOpened() {
        settings.lastOpened = now()
        settings.sent = 0
        cancelWaiting()
    }

    /// DayLedger is running in the background: sends the nudge that is due, if any. Returns the
    /// one that was sent (or is being held until quiet hours end).
    @discardableResult
    func checkInBackground() async -> ComeBackNudgePlan.Stage? {
        guard settings.isEnabled else { return nil }
        let now = now()
        guard let lastOpened = settings.lastOpened else {
            // Never recorded (first run in the background, or after an erase): count from now.
            settings.lastOpened = now
            settings.sent = 0
            return nil
        }
        guard let stage = ComeBackNudgePlan.due(lastOpened: lastOpened, sent: settings.sent, now: now) else { return nil }
        await scheduler.deliver(id: stage.notificationID, title: stage.title, body: stage.body)
        // Switched off, or the app opened, while it was being sent.
        guard settings.isEnabled, settings.lastOpened == lastOpened else {
            scheduler.cancel(id: stage.notificationID)
            return nil
        }
        // The weekly cap may have dropped it: it is tried again at the next background run.
        guard wasAdmitted(stage, since: now) else { return nil }
        settings.sent = stage.rawValue
        return stage
    }

    /// Turns the nudges on or off. Turning them on asks for permission to send notifications if
    /// that hasn't been decided yet. Returns whether they're on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        guard enabled else {
            settings.isEnabled = false
            cancelWaiting()
            return false
        }
        let allowed = await scheduler.requestAuthorization()
        settings.isEnabled = allowed
        return allowed
    }

    /// The policy scheduler records every alert it lets through (sent now, or held until quiet
    /// hours end) in the alert log. Other schedulers (tests, sample data) apply no cap.
    private func wasAdmitted(_ stage: ComeBackNudgePlan.Stage, since date: Date) -> Bool {
        guard scheduler is PolicyNotificationScheduler else { return true }
        guard let shown = preferences.alertLog[stage.notificationID] else { return false }
        return shown >= date.addingTimeInterval(-1)
    }

    private func cancelWaiting() {
        for stage in ComeBackNudgePlan.Stage.allCases { scheduler.cancel(id: stage.notificationID) }
    }

    // MARK: - The running app

    /// Creates the running app's instance for `environment` and starts watching for the app
    /// coming to the front.
    static func start(in environment: AppEnvironment) {
        current?.stopObserving()
        let service = ComeBackNudgeService(defaults: environment.defaults, scheduler: environment.notificationScheduler)
        current = service
        // UI tests and sample data: nothing to nudge about, and their defaults are thrown away.
        guard !environment.isUITesting else {
            BackgroundRefresh.onBackgroundRun = nil
            return
        }
        service.observeApplication()
        // `BackgroundRefresh` also calls this when the app comes to the front or leaves, hence
        // the check that it really is running in the background.
        BackgroundRefresh.onBackgroundRun = {
            guard let service = ComeBackNudgeService.current, UIApplication.shared.applicationState == .background else { return }
            await service.checkInBackground()
        }
    }

    private func observeApplication() {
        // Coming to the front and leaving both count as "open", so a long session is measured
        // from its end.
        for name in [UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.appOpened() }
            })
        }
        if UIApplication.shared.applicationState == .active { appOpened() }
    }

    private func stopObserving() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }
}
