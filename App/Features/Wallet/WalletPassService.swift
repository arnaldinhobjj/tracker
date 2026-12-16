import AccountKit
import Foundation
import PassKit
import SharedModels

/// Settings → Apple Wallet: the DayLedger pass. It shows the budget used this month or one
/// savings goal's progress, as a percentage only (never an amount or a goal's name). The
/// `wallet-pass` function signs it and keeps the percentage so Wallet can fetch updates; after
/// each bank update this sends the new percentage when it changed. Opt-in, needs an account, and
/// never for sample data or UI tests.
@MainActor
final class WalletPassService {
    /// The running app's instance (set by `start(in:)`), for the Settings section.
    static var current: WalletPassService?

    let settings: WalletPassSettings
    private let rest: SupabaseRESTClient?
    private let appSettings: AppSettings
    private let repository: TransactionRepository
    private let goals: GoalRepository
    private let isSampleData: Bool
    private let calendar: Calendar
    private let now: () -> Date

    init(rest: SupabaseRESTClient?, appSettings: AppSettings, repository: TransactionRepository, goals: GoalRepository,
         defaults: UserDefaults, isSampleData: Bool, calendar: Calendar = .current, now: @escaping () -> Date = Date.init) {
        settings = WalletPassSettings(defaults: defaults)
        self.rest = rest
        self.appSettings = appSettings
        self.repository = repository
        self.goals = goals
        self.isSampleData = isSampleData
        self.calendar = calendar
        self.now = now
    }

    /// Creates the running app's instance and has it update the pass after every bank sync
    /// (keeping whatever else listens to the sync).
    static func start(in environment: AppEnvironment) {
        let service = WalletPassService(rest: environment.cloudREST, appSettings: environment.settings,
                                        repository: environment.transactionRepository, goals: environment.cloudSync.goals,
                                        defaults: environment.defaults, isSampleData: environment.isUITesting)
        current = service
        guard !environment.isUITesting else { return }
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [service] in
            synced?()
            Task { await service.sendUpdate() }
        }
    }

    /// The backend is there and this device can add passes. False in UI tests and the developer
    /// account (no backend), and on devices without Wallet.
    var canAddPasses: Bool { rest != nil && !isSampleData && PKAddPassesViewController.canAddPasses() }

    /// The goals that can go on the pass: those still being saved for, with a target.
    func goalChoices() -> [SavingsGoal] {
        GoalsOverview(goals.goals(), completed: CompletedGoals(defaults: settings.defaults), now: now(), calendar: calendar)
            .goals.filter { $0.targetMinor > 0 }
    }

    /// What the pass would show for this choice now. Nil without budgets, or for a goal that's gone.
    func content(for choice: WalletPassChoice) -> WalletPassContent? {
        switch choice {
        case .budget:
            let budgets = appSettings.categoryBudgets
            guard !budgets.isEmpty else { return nil }
            let month = SpendingInsights.month(containing: now(), calendar: calendar)
            let spending = SpendingInsights.byCategory(repository.transactions(from: month.start, to: month.end))
            let rollover = BudgetRollover.carries(budgets: budgets, into: month, calendar: calendar) {
                repository.transactions(from: $0, to: $1)
            }
            return WalletPassContent.budget(BudgetCalculator.statuses(budgets: budgets, spending: spending, rollover: rollover))
        case .goal(let id):
            return goals.goal(id: id).flatMap(WalletPassContent.goal)
        }
    }

    /// Asks the backend for the signed pass showing this choice.
    func makePass(for choice: WalletPassChoice) async throws -> PKPass {
        guard let rest, !isSampleData else { throw WalletPassError.unavailable }
        guard let content = content(for: choice) else { throw WalletPassError.nothingToShow }
        let data = try await rest.invokeFunction(Self.passPath, body: content.body())
        let pass = try PKPass(data: data)
        return pass
    }

    /// The pass was added (or the add sheet closed): keep it updated with this choice.
    func didAddPass(showing choice: WalletPassChoice) {
        settings.choice = choice
        settings.isOn = true
        settings.lastSent = content(for: choice)
    }

    /// Stops sending updates. The pass stays in Wallet until the user removes it there.
    func stopUpdating() {
        settings.isOn = false
        settings.lastSent = nil
    }

    /// Sends the pass's new percentage when it changed since the last one sent.
    func sendUpdate() async {
        guard settings.isOn, !isSampleData, let rest, let choice = settings.choice,
              let content = content(for: choice), content != settings.lastSent else { return }
        do {
            _ = try await rest.invokeFunction(Self.updatePath, body: content.body())
            settings.lastSent = content
        } catch {
            // Tried again after the next bank update.
        }
    }

    nonisolated static let passPath = "wallet-pass/pass"
    nonisolated static let updatePath = "wallet-pass/update"
}

enum WalletPassError: LocalizedError {
    case unavailable
    case nothingToShow

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Apple Wallet passes aren't available yet.")
        case .nothingToShow: String(localized: "There's nothing to show yet: set a budget in Insights, or pick a goal with a target.")
        }
    }
}

/// The pass's settings, in the app's defaults.
struct WalletPassSettings {
    let defaults: UserDefaults

    enum Keys {
        static let isOn = "walletPass.enabled"
        static let choice = "walletPass.choice"
        static let lastSent = "walletPass.lastSent"
    }

    /// Off until a pass is added.
    var isOn: Bool {
        get { defaults.bool(forKey: Keys.isOn) }
        nonmutating set { defaults.set(newValue, forKey: Keys.isOn) }
    }

    var choice: WalletPassChoice? {
        get { defaults.string(forKey: Keys.choice).flatMap(WalletPassChoice.init(rawValue:)) }
        nonmutating set { defaults.set(newValue?.rawValue, forKey: Keys.choice) }
    }

    /// What the pass shows now, as last sent.
    var lastSent: WalletPassContent? {
        get { defaults.data(forKey: Keys.lastSent).flatMap { try? JSONDecoder().decode(WalletPassContent.self, from: $0) } }
        nonmutating set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.lastSent) }
    }
}
