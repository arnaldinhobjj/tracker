import Foundation
import SharedModels

/// Settings → Notifications → Low balance warning. After the balances update (every bank sync), if
/// the balances minus the regular payments due before the next payday (the Until payday forecast's
/// figures) fall below the amount chosen (£0 at first), one notification says so. At most one per
/// pay period. Tapping it opens Insights, where the Until payday card shows the detail. Off until
/// switched on; worked out on this iPhone, nothing is sent anywhere, and never for sample data.
@MainActor
final class LowBalanceAlertService {
    nonisolated static let notificationPrefix = "app.dayledger.low-balance."

    /// The amounts offered in Settings, in pence.
    static let thresholds = [0, 5_000, 10_000, 20_000, 50_000]

    /// The running app's instance (set by `start(in:)`), for the switch in Settings.
    static var current: LowBalanceAlertService?

    let settings: LowBalanceAlertSettings
    private let forecast: () -> PaydayForecast?
    private let scheduler: NotificationScheduling
    private let calendar: Calendar
    private let now: () -> Date
    /// Sample data (and UI tests) never send it.
    private let isSampleData: Bool

    init(forecast: @escaping () -> PaydayForecast?, scheduler: NotificationScheduling, defaults: UserDefaults,
         isSampleData: Bool, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        settings = LowBalanceAlertSettings(defaults: defaults)
        self.forecast = forecast
        self.scheduler = scheduler
        self.calendar = calendar
        self.now = now
        self.isSampleData = isSampleData
    }

    /// Creates the running app's instance and has it look again once the balances and the payday
    /// forecast have been refreshed after a sync. Registered after `PaydayForecastService.start(in:)`,
    /// so the forecast is up to date. Sample data and UI tests get the switch but no hook.
    static func start(in environment: AppEnvironment) {
        let service = LowBalanceAlertService(forecast: { PaydayForecastService.current?.forecast },
                                             scheduler: environment.notificationScheduler, defaults: environment.defaults,
                                             isSampleData: environment.isUITesting)
        current = service
        guard !environment.isUITesting else { return }
        let fetchBalances = environment.transactionSync.fetchBalances
        environment.transactionSync.fetchBalances = { [service] now in
            await fetchBalances?(now)
            await service.check()
        }
    }

    nonisolated static func notificationID(payday: String) -> String { notificationPrefix + payday }

    /// Turns the warning on (asking for permission first) or off. Returns whether it's on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled, !(await scheduler.requestAuthorization()) {
            settings.isEnabled = false
            return false
        }
        settings.isEnabled = enabled
        if enabled { await check() }
        return enabled
    }

    /// A new amount: looks again straight away, in case the balance is now under it.
    func setThreshold(_ minor: Int) async {
        settings.thresholdMinor = minor
        await check()
    }

    /// Sends this pay period's warning if the balance calls for it and it hasn't been sent yet.
    func check() async {
        guard settings.isEnabled, !isSampleData, let forecast = forecast() else { return }
        guard let plan = LowBalancePlan.make(forecast: forecast, thresholdMinor: settings.thresholdMinor,
                                             sentPayday: settings.sentPayday, now: now(), calendar: calendar) else { return }
        // Recorded first: a second sync finishing meanwhile mustn't send it twice.
        settings.sentPayday = plan.payday
        await scheduler.deliver(id: Self.notificationID(payday: plan.payday), title: plan.title, body: plan.body)
    }
}

/// Whether the low balance warning is due, and what it says. Pure, for the tests.
struct LowBalancePlan: Equatable {
    /// The payday the warning is for ("2026-12-25"): one per pay period.
    let payday: String
    /// Balances now, after pending payments the bank hasn't taken off yet, minus the regular
    /// payments due before payday.
    let leftMinor: Int
    let thresholdMinor: Int
    let currency: String
    /// Days until payday.
    let days: Int

    /// What's left after the bills: the forecast's balances now (minus pending payments the bank
    /// hasn't taken off yet) minus the regular payments due before payday. Income due before
    /// payday isn't counted: it may come late.
    static func leftAfterBills(_ forecast: PaydayForecast) -> Int {
        forecast.startMinor - forecast.pendingNotInBalanceMinor - forecast.paymentsMinor
    }

    /// "2026-12-25" for the forecast's payday, in `calendar`'s time zone.
    static func paydayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Nil when it isn't due: what's left stays at or above the threshold, it was already sent for
    /// this payday, or payday is today or has passed.
    static func make(forecast: PaydayForecast, thresholdMinor: Int, sentPayday: String?, now: Date,
                     calendar: Calendar = .current) -> LowBalancePlan? {
        guard forecast.payday > calendar.startOfDay(for: now) else { return nil }
        let key = paydayKey(forecast.payday, calendar: calendar)
        guard sentPayday != key else { return nil }
        let left = leftAfterBills(forecast)
        guard left < thresholdMinor else { return nil }
        return LowBalancePlan(payday: key, leftMinor: left, thresholdMinor: thresholdMinor,
                              currency: forecast.currency, days: forecast.days)
    }

    var title: String {
        leftMinor < 0 ? String(localized: "Your balance may not cover the bills before payday")
                      : String(localized: "Your balance is running low before payday")
    }

    var body: String {
        let bills = MoneyFormatting.string(minorUnits: abs(leftMinor), currencyCode: currency)
        if leftMinor < 0 {
            return days == 1
                ? String(localized: "After the regular payments due before payday tomorrow, you'd be about \(bills) short.")
                : String(localized: "After the regular payments due in the \(days) days before payday, you'd be about \(bills) short.")
        }
        return days == 1
            ? String(localized: "After the regular payments due before payday tomorrow, about \(bills) is left.")
            : String(localized: "After the regular payments due in the \(days) days before payday, about \(bills) is left.")
    }
}

/// The low balance warning's own settings, in the app's defaults (so "Delete all my data" removes
/// them). Nothing is cached, so every reader sees the latest values.
struct LowBalanceAlertSettings {
    let defaults: UserDefaults

    enum Keys {
        static let enabled = "lowBalanceAlert.enabled"
        static let threshold = "lowBalanceAlert.thresholdMinor"
        static let sentPayday = "lowBalanceAlert.sentPayday"
    }

    /// Off at first.
    var isEnabled: Bool {
        get { defaults.bool(forKey: Keys.enabled) }
        nonmutating set { defaults.set(newValue, forKey: Keys.enabled) }
    }

    /// Warn below this, in pence. £0 at first.
    var thresholdMinor: Int {
        get { max(0, defaults.integer(forKey: Keys.threshold)) }
        nonmutating set { defaults.set(max(0, newValue), forKey: Keys.threshold) }
    }

    /// The payday ("2026-12-25") the warning was last sent for.
    var sentPayday: String? {
        get { defaults.string(forKey: Keys.sentPayday) }
        nonmutating set { defaults.set(newValue, forKey: Keys.sentPayday) }
    }
}
