import Foundation
import Observation
import SharedModels

/// The year story for the app: what there is to tell, whether its banner is showing, and whether
/// the story is open.
///
/// Worked out from the cached transactions (never the network), and only while it is offered:
/// from 15 December to 15 January (`YearRecapOffer`), for the year ending or just ended. The
/// banner shows until it is closed or the story has been opened from it; the story stays
/// reachable from the Insights tab for the rest of the window.
@MainActor
@Observable
final class YearRecapModel {
    /// Where the transactions come from.
    enum Source: Equatable {
        /// The app's own transactions (in sample-data mode, the sample ones in memory).
        case repository
        /// Nothing: UI tests run on a made-up "today", and a banner that comes and goes with the
        /// real date would move their screens about.
        case off
        /// UI tests that ask for the year story: two years of `SampleData`, telling last year's,
        /// with the banner on any date.
        case sample

        static let uiTestArgument = "-UITestYearRecap"

        /// UI tests turn the year story off: `-UITestMockData`, and the sample-data tests that
        /// switch sample data on with `-sampleData.active` (no person launches the app with
        /// arguments). `-UITestMockData -UITestYearRecap` asks for it.
        static func from(arguments: [String]) -> Source {
            if arguments.contains("-UITestMockData") {
                return arguments.contains(uiTestArgument) ? .sample : .off
            }
            return arguments.contains("-sampleData.active") ? .off : .repository
        }
    }

    /// The year (`YearRecapOffer.key`) whose banner was closed. Kept with the app's other
    /// preferences, so "Delete all my data" clears it.
    static let dismissedKey = "recap.dismissedYear"
    /// Days of sample transactions for UI tests: enough for all of last year and the one before,
    /// whatever today's date (on 31 December, that reaches back almost three years).
    static let sampleDays = 1_100

    /// The running app's instance (set by `start(in:)`).
    private(set) static var current: YearRecapModel?

    /// Registers the app's year story model, reloaded after every bank sync (which is what
    /// brings in older history; whatever else listens to it is kept).
    static func start(in environment: AppEnvironment) {
        let model = YearRecapModel(environment: environment)
        current = model
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [weak model] in
            synced?()
            model?.reload()
        }
    }

    /// The year's story. Nil outside the window, or without three months of that year's history.
    private(set) var recap: YearRecap?
    /// The "your year in review" banner is showing.
    private(set) var showsBanner = false
    /// The story is open.
    var isShowingStory = false
    /// The story is told from made-up transactions (UI tests), which are never shared.
    var usesSampleData: Bool { source == .sample }

    private let repository: TransactionRepository
    private let budgets: @MainActor () -> [SpendCategory: Int]
    private let defaults: UserDefaults
    private let source: Source
    private let lastCloudSync: @MainActor () -> Date?
    private let now: () -> Date
    private let calendar: Calendar

    init(repository: TransactionRepository, budgets: @escaping @MainActor () -> [SpendCategory: Int], defaults: UserDefaults,
         source: Source = .from(arguments: ProcessInfo.processInfo.arguments),
         lastCloudSync: @escaping @MainActor () -> Date? = { nil }, now: @escaping () -> Date = Date.init,
         calendar: Calendar = .current) {
        self.repository = repository
        self.budgets = budgets
        self.defaults = defaults
        self.source = source
        self.lastCloudSync = lastCloudSync
        self.now = now
        self.calendar = calendar
    }

    convenience init(environment: AppEnvironment) {
        self.init(repository: environment.transactionRepository,
                  budgets: { [settings = environment.settings] in settings.categoryBudgets },
                  defaults: environment.defaults,
                  lastCloudSync: { [cloudSync = environment.cloudSync] in cloudSync.lastSync })
    }

    /// When cloud sync last pulled changes from another device. Read by a view, so a pull
    /// (which can bring in older history) reloads the story.
    var cloudSyncStamp: Date? { lastCloudSync() }

    /// Works the story out again (cheap outside the window: nothing is read then).
    func reload() {
        let now = now()
        let latest: YearRecap?
        let dismissed = defaults.string(forKey: Self.dismissedKey)
        let offered: Bool
        switch source {
        case .off:
            latest = nil
            offered = false
        case .sample:
            let year = Self.sampleYear(now: now, calendar: calendar)
            let transactions = SampleData.transactions(asOf: now, days: Self.sampleDays, calendar: calendar)
            latest = YearRecap.make(from: transactions, budgets: budgets(), year: year, now: now, calendar: calendar)
            offered = dismissed != YearRecapOffer.key(for: year, calendar: calendar)
        case .repository:
            guard YearRecapOffer.isInWindow(now: now, calendar: calendar) else {
                latest = nil
                offered = false
                break
            }
            let year = YearRecapOffer.recapYear(now: now, calendar: calendar)
            let start = calendar.date(byAdding: .year, value: -1, to: year.start) ?? year.start
            latest = YearRecap.make(from: repository.transactions(from: start, to: min(now, year.end)), budgets: budgets(),
                                    year: year, now: now, firstTransaction: repository.earliestTransactionDate(),
                                    calendar: calendar)
            offered = YearRecapOffer.showsBanner(now: now, dismissedKey: dismissed, calendar: calendar)
        }
        if latest != recap { recap = latest }
        let shows = latest != nil && offered
        if shows != showsBanner { showsBanner = shows }
    }

    /// UI tests tell last year's story, which two years of sample data always cover in full.
    static func sampleYear(now: Date, calendar: Calendar) -> DateInterval {
        let lastYear = calendar.date(byAdding: .year, value: -1, to: now) ?? now
        return calendar.dateInterval(of: .year, for: lastYear) ?? DateInterval(start: now, duration: 0)
    }

    /// Opens the story. From the banner, that also puts the banner away: it has done its job.
    func open(fromBanner: Bool = false) {
        // Today's payments and budget changes don't reload this model: present a fresh story.
        reload()
        guard recap != nil else { return }
        if fromBanner { dismissBanner() }
        isShowingStory = true
    }

    /// Closes the banner for this year's story.
    func dismissBanner() {
        if let recap, let year = calendar.dateInterval(of: .year, for: recap.period.start) {
            defaults.set(YearRecapOffer.key(for: year, calendar: calendar), forKey: Self.dismissedKey)
        }
        showsBanner = false
    }
}
