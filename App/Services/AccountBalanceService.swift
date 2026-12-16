import BankKit
import Foundation
import Observation
import SharedModels
import WidgetKit

/// The balances of the connected accounts and cards, and their daily history, for the Balances
/// card in Insights. Fetched after every bank sync (at most every `minimumInterval`) and kept in
/// this environment's defaults only: never synced, exported or sent to the AI. The balances widget
/// shows them only once the user turns it on in Settings (`isWidgetEnabled`).
/// "Delete all my data" and switching accounts wipe the defaults, and with them the history.
@MainActor
@Observable
final class AccountBalanceService {
    nonisolated static let storageKey = "balances.history"
    nonisolated static let lastFetchKey = "balances.lastFetch"
    /// The banks connected at the last fetch: a newly connected bank is fetched straight away.
    nonisolated static let lastFetchConnectionsKey = "balances.lastFetchConnections"
    /// Banks limit how often their data can be read without the user present, so a sync soon
    /// after the last one reuses the balances it got.
    nonisolated static let minimumInterval: TimeInterval = 15 * 60

    /// The running app's instance (set by `start(in:)`), for the Balances card.
    static var current: AccountBalanceService?

    /// What the card shows, for the banks connected now.
    private(set) var summary: BalancesSummary = .empty

    private let bank: BankService
    private let defaults: UserDefaults
    private let calendar: Calendar
    @ObservationIgnored private var history: BalanceHistory

    /// The balances widget is on (Settings). Off unless the user turns it on.
    private(set) var isWidgetEnabled: Bool
    /// Where the balances widget reads from. Nil in sample data, UI tests and the developer
    /// account, like the other widgets' files (set by `start(in:)`).
    @ObservationIgnored var widgetStore: BalancesWidgetStore?
    @ObservationIgnored var reloadWidget: () -> Void = {
        WidgetCenter.shared.reloadTimelines(ofKind: BalancesWidgetStore.widgetKind)
    }

    init(bank: BankService, defaults: UserDefaults, calendar: Calendar = .current, now: Date = Date()) {
        self.bank = bank
        self.defaults = defaults
        self.calendar = calendar
        isWidgetEnabled = defaults.bool(forKey: BalancesWidgetStore.enabledKey)
        history = defaults.data(forKey: Self.storageKey).flatMap { try? JSONDecoder().decode(BalanceHistory.self, from: $0) }
            ?? BalanceHistory()
        reload(now: now)
    }

    /// Creates the running app's instance and has every bank sync fetch the balances too.
    static func start(in environment: AppEnvironment) {
        let service = AccountBalanceService(bank: environment.bankService, defaults: environment.defaults)
        service.widgetStore = environment.widgetPublisher.balancesStore
        service.publishWidget()
        current = service
        environment.transactionSync.fetchBalances = { [service] now in await service.refresh(now: now) }
    }

    var lastFetch: Date? { defaults.object(forKey: Self.lastFetchKey) as? Date }

    /// Fetches the balances, unless they were fetched less than `minimumInterval` ago.
    func refresh(now: Date = Date(), force: Bool = false) async {
        let connected = Set(bank.connections().map(\.id))
        guard !connected.isEmpty else {
            if !history.latest.isEmpty || !history.days.isEmpty {
                history.removeAll()
                defaults.removeObject(forKey: Self.lastFetchKey)
                defaults.removeObject(forKey: Self.lastFetchConnectionsKey)
                save()
            }
            reload(now: now)
            return
        }
        let sameBanks = Set(defaults.stringArray(forKey: Self.lastFetchConnectionsKey) ?? []) == connected
        if !force, sameBanks, let lastFetch, lastFetch <= now, now.timeIntervalSince(lastFetch) < Self.minimumInterval {
            reload(now: now)
            return
        }
        let result = await bank.fetchBalances()
        // A bank disconnected while the fetch was running drops out here.
        let stillConnected = Set(bank.connections().map(\.id))
        history.record(result.balances, refreshedConnectionIDs: result.refreshedConnectionIDs,
                       connectedIDs: stillConnected, now: now, calendar: calendar)
        if !result.refreshedConnectionIDs.isEmpty {
            defaults.set(now, forKey: Self.lastFetchKey)
            defaults.set(connected.sorted(), forKey: Self.lastFetchConnectionsKey)
        }
        save()
        reload(now: now)
    }

    /// Works the card's figures out again, e.g. after a bank was disconnected.
    func reload(now: Date = Date()) {
        let latest = history.summary(connectedIDs: Set(bank.connections().map(\.id)), now: now, calendar: calendar)
        if latest != summary { summary = latest }
        publishWidget()
    }

    /// Turns the balances widget on or off. Off removes its file, so it shows nothing.
    func setWidgetEnabled(_ enabled: Bool) {
        guard enabled != isWidgetEnabled else { return }
        isWidgetEnabled = enabled
        defaults.set(enabled, forKey: BalancesWidgetStore.enabledKey)
        publishWidget()
    }

    /// Writes the balances for the widget while it's on (and reloads it when they changed);
    /// removes them while it's off.
    func publishWidget() {
        guard let widgetStore else { return }
        let changed = isWidgetEnabled && !summary.isEmpty
            ? widgetStore.saveIfChanged(BalancesWidgetSnapshot(summary))
            : widgetStore.delete()
        if changed { reloadWidget() }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(history) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
