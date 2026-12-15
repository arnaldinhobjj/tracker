import Foundation
import Observation
import SharedModels
import WidgetKit

/// Works out the Until payday forecast once for Insights, Today and the Until payday widget, so
/// all three show the same figures. Refreshed after each sync (once the balances are in), when
/// Today or Insights appears, and when the balances change. Everything stays on this iPhone; the
/// widget gets only the range and the payday, written to the App Group (never in UI tests, sample
/// data or the developer account).
@MainActor
@Observable
final class PaydayForecastService {
    /// The running app's instance (set by `start(in:)`).
    static var current: PaydayForecastService?

    /// Nil when there's nothing to go on (no balances, no payday DayLedger can expect, or too
    /// little history).
    private(set) var forecast: PaydayForecast?

    @ObservationIgnored private let repository: TransactionRepository
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let balances: () -> BalancesSummary
    @ObservationIgnored private let store: PaydayWidgetStore?
    @ObservationIgnored private let reloadWidget: () -> Void
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var generation = 0

    init(repository: TransactionRepository, settings: AppSettings, balances: @escaping () -> BalancesSummary,
         store: PaydayWidgetStore?, calendar: Calendar = .current,
         reloadWidget: @escaping () -> Void = { WidgetCenter.shared.reloadTimelines(ofKind: PaydayWidgetStore.widgetKind) }) {
        self.repository = repository
        self.settings = settings
        self.balances = balances
        self.store = store
        self.calendar = calendar
        self.reloadWidget = reloadWidget
    }

    /// Creates the running app's instance and refreshes it after every sync. Registered after
    /// `AccountBalanceService.start(in:)`, so the balances are fetched first.
    static func start(in environment: AppEnvironment) {
        let widgetStore = environment.isUITesting || environment.account.isDeveloperAccount
            ? nil : PaydayWidgetStore(appGroupID: environment.configuration.appGroupID)
        let service = PaydayForecastService(repository: environment.transactionRepository, settings: environment.settings,
                                            balances: { AccountBalanceService.current?.summary ?? .empty },
                                            store: widgetStore)
        current = service
        let fetchBalances = environment.transactionSync.fetchBalances
        environment.transactionSync.fetchBalances = { [service] now in
            await fetchBalances?(now)
            await service.refresh(now: now)
        }
    }

    /// Works the forecast out again: the history is read here (the store lives on the main
    /// actor), the sums are done off the main thread.
    func refresh(now: Date = Date()) async {
        generation += 1
        let generation = generation
        let summary = balances()
        guard !summary.isEmpty else {
            apply(nil, now: now)
            return
        }
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -PaydayForecast.yearlyHistoryDays, to: today) ?? today
        let history = repository.transactions(from: start, to: now.addingTimeInterval(1))
        let firstDay = repository.earliestTransactionDate()
        let hidden = settings.hiddenRegularPayments
        let calendar = calendar
        let result = await Task.detached(priority: .utility) {
            PaydayForecast.make(balances: summary, history: history, hiddenPaymentIDs: hidden, firstDay: firstDay,
                                now: now, calendar: calendar)
        }.value
        // A newer refresh started meanwhile: its result wins.
        guard generation == self.generation else { return }
        apply(result, now: now)
    }

    /// "Delete all my data": forgets the forecast and removes the widget's copy.
    func clear() {
        generation += 1
        forecast = nil
        if let store, store.load() != nil {
            store.delete()
            reloadWidget()
        }
    }

    private func apply(_ result: PaydayForecast?, now: Date) {
        if result != forecast { forecast = result }
        guard let store else { return }
        guard let result else {
            if store.load() != nil {
                store.delete()
                reloadWidget()
            }
            return
        }
        let snapshot = PaydayWidgetSnapshot(result, generatedAt: now)
        if let saved = store.load(), saved.hasSameContent(as: snapshot) { return }
        try? store.save(snapshot)
        reloadWidget()
    }
}
