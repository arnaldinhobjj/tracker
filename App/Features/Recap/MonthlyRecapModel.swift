import Foundation
import Observation
import SharedModels

/// Last month's recap for the app: what there is to tell, whether its banner is showing, and
/// whether the story is open.
///
/// The recap is worked out from the cached transactions (never the network). The banner shows
/// from the 1st to the 7th until it is closed or the story has been opened from it; the recap
/// itself stays reachable all month from the Insights tab.
@MainActor
@Observable
final class MonthlyRecapModel {
    /// Where the transactions come from.
    enum Source: Equatable {
        /// The app's own transactions.
        case repository
        /// Nothing: UI tests run on a made-up "today", and a banner that comes and goes with the
        /// real date would move their screens about.
        case off
        /// UI tests that ask for the recap: months of `SampleData`, with the banner on any date.
        case sample

        static let uiTestArgument = "-UITestRecap"

        /// `-UITestMockData` turns the recap off unless `-UITestRecap` asks for it.
        static func from(arguments: [String]) -> Source {
            guard arguments.contains("-UITestMockData") else { return .repository }
            return arguments.contains(uiTestArgument) ? .sample : .off
        }
    }

    /// The month (`MonthlyRecapOffer.key`) whose banner was closed. Kept with the app's other
    /// preferences, so "Delete all my data" clears it.
    static let dismissedKey = "recap.dismissedMonth"

    /// Last month's recap. Nil when that month had no spending.
    private(set) var recap: MonthlyRecap?
    /// The "your recap is ready" banner is showing.
    private(set) var showsBanner = false
    /// The story is open.
    var isShowingStory = false

    private let repository: TransactionRepository
    private let budgets: @MainActor () -> [SpendCategory: Int]
    private let defaults: UserDefaults
    private let source: Source
    private let now: () -> Date
    private let calendar: Calendar

    init(repository: TransactionRepository, budgets: @escaping @MainActor () -> [SpendCategory: Int], defaults: UserDefaults,
         source: Source = .from(arguments: ProcessInfo.processInfo.arguments), now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current) {
        self.repository = repository
        self.budgets = budgets
        self.defaults = defaults
        self.source = source
        self.now = now
        self.calendar = calendar
    }

    convenience init(environment: AppEnvironment) {
        self.init(repository: environment.transactionRepository,
                  budgets: { [settings = environment.settings] in settings.categoryBudgets },
                  defaults: environment.defaults)
    }

    /// Works the recap out again: after a bank refresh, a sync from another device, a category
    /// change, or when the app comes back (the month may have changed).
    func reload() {
        let now = now()
        let month = MonthlyRecapOffer.recapMonth(now: now, calendar: calendar)
        let transactions: [BankTransaction]
        let first: Date?
        switch source {
        case .off:
            recap = nil
            showsBanner = false
            return
        case .sample:
            transactions = SampleData.transactions(asOf: now, calendar: calendar)
            first = transactions.map(\.timestamp).min()
        case .repository:
            let previous = SpendingInsights.previousMonth(before: month, calendar: calendar)
            transactions = repository.transactions(from: previous.start, to: month.end)
            first = repository.earliestTransactionDate()
        }
        let latest = MonthlyRecap.make(from: transactions, budgets: budgets(), month: month, firstTransaction: first,
                                       calendar: calendar)
        if latest != recap { recap = latest }

        let dismissed = defaults.string(forKey: Self.dismissedKey)
        let offered = source == .sample
            ? dismissed != MonthlyRecapOffer.key(for: month, calendar: calendar)
            : MonthlyRecapOffer.showsBanner(now: now, dismissedKey: dismissed, calendar: calendar)
        let shows = latest != nil && offered
        if shows != showsBanner { showsBanner = shows }
    }

    /// Opens the story. From the banner, that also puts the banner away: it has done its job.
    func open(fromBanner: Bool = false) {
        // Budgets can change without any of the reload hooks firing (the budget editor), and
        // they decide which streak the story tells: always present a fresh recap.
        reload()
        guard recap != nil else { return }
        if fromBanner { dismissBanner() }
        isShowingStory = true
    }

    /// Closes the banner until next month's recap.
    func dismissBanner() {
        if let recap {
            defaults.set(MonthlyRecapOffer.key(for: recap.month, calendar: calendar), forKey: Self.dismissedKey)
        }
        showsBanner = false
    }
}
