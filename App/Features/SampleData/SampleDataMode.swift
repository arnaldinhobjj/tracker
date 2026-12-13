import BankKit
import Foundation
import SecureStore
import SharedModels

/// "Try with sample data": the whole app filled with made-up transactions, before a bank is
/// connected.
///
/// Sample data never mixes with real data. While it is on, the app runs on a separate
/// `AppEnvironment` (as the developer account and UI tests do): storage in memory only, a made-up
/// bank, no backend or cloud sync, no widget store, no real calendars, no notifications and its
/// own settings. It comes with a few sample savings goals too, kept in that in-memory store, so
/// they can't sync either. The
/// user's real store, Keychain, account and widget are not opened, so nothing made up can sync,
/// reach a widget or be left behind. Leaving drops that environment and goes back to the real one.
@MainActor
enum SampleDataMode {
    /// "Sample data is on", in the app's standard defaults (the choice survives a relaunch).
    static let activeKey = "sampleData.active"
    /// Settings changed while trying the app (budgets and so on); erased on the way in and out.
    static let settingsSuite = "app.dayledger.sampledata"

    /// Sample data was turned on or off: the app rebuilds its services (registered by `AppEnvironment`).
    static var onChange: (@MainActor () -> Void)?

    static func isActive(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: activeKey)
    }

    /// Switches the app to sample data.
    static func enter(defaults: UserDefaults = .standard) {
        guard !isActive(defaults: defaults) else { return }
        eraseSettings()
        defaults.set(true, forKey: activeKey)
        onChange?()
    }

    /// Removes all sample data and goes back to the user's own (empty or real) data.
    static func leave(defaults: UserDefaults = .standard) {
        guard isActive(defaults: defaults) else { return }
        defaults.removeObject(forKey: activeKey)
        eraseSettings()
        onChange?()
    }

    /// Leaves if sample data is on. Returns whether it was.
    @discardableResult
    static func leaveIfActive(defaults: UserDefaults = .standard) -> Bool {
        guard isActive(defaults: defaults) else { return false }
        leave(defaults: defaults)
        return true
    }

    /// The transactions themselves live in memory and go with the environment; this is the rest.
    static func eraseSettings() {
        UserDefaults.standard.removePersistentDomain(forName: settingsSuite)
    }

    /// The environment sample data runs on. Built like the UI-test one, which is what keeps it
    /// off the backend, the widget and the real calendars.
    static func makeEnvironment(configuration: AppConfiguration, now: @escaping @Sendable () -> Date = Date.init) -> AppEnvironment {
        let environment = AppEnvironment(
            configuration: configuration,
            modelContainer: PersistenceController.makeContainer(appGroupID: "", inMemory: true),
            defaults: UserDefaults(suiteName: settingsSuite) ?? UserDefaults(suiteName: "sampledata.\(UUID().uuidString)") ?? .standard,
            secureStore: InMemorySecureStore(),
            bankService: MockBankService.sampleData(now: now),
            isUITesting: true,
            notificationScheduler: SilentNotificationScheduler()
        )
        // Filled in from the first frame; the Today screen's own refresh then finds the same rows.
        try? environment.transactionRepository.apply(SampleData.transactions(asOf: now()), refreshedAccountIDs: [], now: now())
        if environment.settings.categoryBudgets.isEmpty {
            environment.settings.categoryBudgets = SampleData.budgets
        }
        // Straight into the store: saving through the goals screen would ask for a cloud sync,
        // which has no account to reach here anyway.
        let goals = environment.cloudSync.goals
        if goals.goals().isEmpty {
            for goal in SampleData.goals(asOf: now()) {
                try? goals.save(goal, now: now())
            }
        }
        // The rows above are fresh, so Today doesn't sync at launch, and balances are only fetched
        // by a sync: fetch the sample bank's now, or the Balances and Until payday cards stay
        // hidden until a pull to refresh.
        let balances = AccountBalanceService.current
        Task { await balances?.refresh(now: now()) }
        return environment
    }
}

/// Sample data's notifications go nowhere. Alerts and reminders can be switched on while trying
/// the app, but a made-up payment must never reach the lock screen, during the trial or after it
/// (a reminder scheduled with the system would outlive the sample environment).
@MainActor
final class SilentNotificationScheduler: NotificationScheduling {
    /// Yes without asking: the system's permission prompt is kept for the user's real data.
    func requestAuthorization() async -> Bool { true }
    func schedule(id: String, title: String, body: String, at date: Date) async {}
    func deliver(id: String, title: String, body: String) async {}
    func cancel(id: String) {}
}
