import BankKit
import CoreSpotlight
import Foundation
import Observation
import SharedModels
import UniformTypeIdentifiers

/// One exact thing in the app that a search result or a notification can lead to.
enum ItemLink: Hashable, Sendable, Identifiable {
    /// All spending with one merchant (as the bank names it).
    case merchant(String)
    /// All spending in one category.
    case category(SpendCategory)
    /// One budget on the Budgets page.
    case budget(SpendCategory)
    /// One regular payment (`RecurringPayment.id`) on the Regular payments page.
    case regularPayment(id: String)

    private static let merchantPrefix = "merchant:"
    private static let categoryPrefix = "category:"
    private static let budgetPrefix = "budget:"
    private static let regularPaymentPrefix = "payment:"

    /// The link as text: what a Spotlight item is filed under.
    var identifier: String {
        switch self {
        case .merchant(let merchant): Self.merchantPrefix + merchant
        case .category(let category): Self.categoryPrefix + category.rawValue
        case .budget(let category): Self.budgetPrefix + category.rawValue
        case .regularPayment(let id): Self.regularPaymentPrefix + id
        }
    }

    /// Reads `identifier` back. Nil when it isn't one of DayLedger's, or names nothing.
    init?(identifier: String) {
        func rest(after prefix: String) -> String? {
            guard identifier.hasPrefix(prefix), identifier.count > prefix.count else { return nil }
            return String(identifier.dropFirst(prefix.count))
        }
        if let merchant = rest(after: Self.merchantPrefix) {
            self = .merchant(merchant)
        } else if let raw = rest(after: Self.categoryPrefix), let category = SpendCategory(rawValue: raw) {
            self = .category(category)
        } else if let raw = rest(after: Self.budgetPrefix), let category = SpendCategory(rawValue: raw) {
            self = .budget(category)
        } else if let id = rest(after: Self.regularPaymentPrefix) {
            self = .regularPayment(id: id)
        } else {
            return nil
        }
    }

    var id: String { identifier }

    /// The tab its page belongs to. A merchant's page opens over whichever tab is showing.
    var tab: RootView.Tab? {
        switch self {
        case .merchant: nil
        case .category, .budget, .regularPayment: .insights
        }
    }

    /// Whether its page is a list in which one row is scrolled to and highlighted.
    var isRowInAList: Bool {
        switch self {
        case .budget, .regularPayment: true
        case .merchant, .category: false
        }
    }
}

/// The exact item a tapped search result or notification asked for. The app's root shows
/// `presented` as a page; the Budgets and Regular payments pages read `focus`, scroll to that
/// row and highlight it.
@MainActor
@Observable
final class ItemLinkCenter {
    static let shared = ItemLinkCenter()

    /// How long a row waits to be scrolled to. After that, opening the page by hand must not
    /// highlight a row from an old tap.
    static let focusLifetime: Duration = .seconds(5)

    /// The page to show.
    var presented: ItemLink?
    /// The row to scroll to and highlight. The page that does it sets this back to nil.
    var focus: ItemLink?
    /// The Insights tab's own figures, once that tab has been built, so a page opened from a
    /// link shows (and changes) the same budgets and regular payments as the tab under it.
    private(set) var insights: InsightsViewModel?

    @ObservationIgnored private var registered: ObjectIdentifier?
    @ObservationIgnored private var focusExpiry: Task<Void, Never>?

    /// Asks for the item's page, and for its row when the page is a list.
    func open(_ link: ItemLink) {
        presented = link
        focus = link.isRowInAList ? link : nil
        focusExpiry?.cancel()
        guard focus != nil else { return }
        focusExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.focusLifetime)
            guard !Task.isCancelled, let self, self.focus == link else { return }
            self.focus = nil
        }
    }

    /// Closes the page a link opened (something else was asked for).
    func close() {
        presented = nil
        focus = nil
        focusExpiry?.cancel()
    }

    /// Called while the Insights tab is being built, so the change is made just after.
    func register(insights model: InsightsViewModel) {
        guard registered != ObjectIdentifier(model) else { return }
        registered = ObjectIdentifier(model)
        Task { [weak self] in
            guard let self, self.registered == ObjectIdentifier(model) else { return }
            self.insights = model
        }
    }

    /// The app moved to other data (sample data on or off, developer sign-in): nothing from
    /// before may be shown.
    func reset() {
        registered = nil
        insights = nil
        presented = nil
        focus = nil
        focusExpiry?.cancel()
    }
}

/// One result in iPhone search.
struct SpotlightEntry: Equatable, Sendable {
    /// `ItemLink.identifier` of the page the result opens.
    var identifier: String
    var title: String
    /// The line under the title.
    var detail: String
}

/// What DayLedger puts in iPhone search: the merchants paid, the categories spent in and the
/// regular payments. No single transactions.
enum SpotlightCatalog {
    /// All of DayLedger's search items, so they can be removed together.
    static let domain = "app.dayledger.items"
    /// The most-paid merchants are kept when there are more than this.
    static let maxMerchants = 300

    static func entries(transactions: [BankTransaction], recurring: [RecurringPayment]) -> [SpotlightEntry] {
        let spending = transactions.filter(SpendingCalculator.isSpend)

        // Each merchant once, with the category of its latest payment.
        var merchants: [String: (count: Int, latest: BankTransaction)] = [:]
        for payment in spending where !payment.merchant.isEmpty {
            if let known = merchants[payment.merchant] {
                merchants[payment.merchant] = (known.count + 1, payment.timestamp > known.latest.timestamp ? payment : known.latest)
            } else {
                merchants[payment.merchant] = (1, payment)
            }
        }
        let merchantEntries = merchants
            .sorted { $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key }
            .prefix(maxMerchants)
            .map { merchant, value in
                SpotlightEntry(identifier: ItemLink.merchant(merchant).identifier, title: MerchantRenames.shown(merchant),
                               detail: String(localized: "Merchant · \(value.latest.category.displayName)"))
            }
            .sorted { ($0.title.lowercased(), $0.identifier) < ($1.title.lowercased(), $1.identifier) }

        let categories = Set(spending.map(\.category))
        let categoryEntries = SpendCategory.allCases.filter(categories.contains).map { category in
            SpotlightEntry(identifier: ItemLink.category(category).identifier, title: category.displayName,
                           detail: String(localized: "Spending category"))
        }

        var seen = Set<String>()
        let paymentEntries = recurring
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.id < $1.id }
            .map { payment in
                SpotlightEntry(identifier: ItemLink.regularPayment(id: payment.id).identifier, title: MerchantRenames.shown(payment.merchant),
                               detail: detail(for: payment))
            }

        return merchantEntries + categoryEntries + paymentEntries
    }

    /// "Regular payment · £10.99 monthly".
    static func detail(for payment: RecurringPayment) -> String {
        let amount = MoneyFormatting.string(minorUnits: payment.amountMinor)
        switch payment.cadence {
        case .weekly: return String(localized: "Regular payment · \(amount) weekly")
        case .monthly: return String(localized: "Regular payment · \(amount) monthly")
        case .yearly: return String(localized: "Regular payment · \(amount) yearly")
        }
    }
}

/// The search index DayLedger's items are kept in.
protocol SearchIndexing: Sendable {
    /// Removes everything filed under `domain`, then adds `entries`.
    func replace(domain: String, with entries: [SpotlightEntry]) async throws
}

/// The iPhone's own search index (Spotlight). It stays on the device.
struct SystemSearchIndex: SearchIndexing {
    func replace(domain: String, with entries: [SpotlightEntry]) async throws {
        guard CSSearchableIndex.isIndexingAvailable() else { return }
        let index = CSSearchableIndex.default()
        try await index.deleteSearchableItems(withDomainIdentifiers: [domain])
        guard !entries.isEmpty else { return }
        let items = entries.map { entry in
            let attributes = CSSearchableItemAttributeSet(contentType: UTType.item)
            attributes.title = entry.title
            attributes.contentDescription = entry.detail
            return CSSearchableItem(uniqueIdentifier: entry.identifier, domainIdentifier: domain, attributeSet: attributes)
        }
        try await index.indexSearchableItems(items)
    }
}

/// Keeps iPhone search in step with DayLedger's data: merchants, categories and regular
/// payments, each opening its page when tapped (`NotificationRouter.handle(searchItemIdentifier:)`).
///
/// Only the user's own bank data is indexed. Sample data, the developer account and UI tests
/// run on a made-up bank and are left out. Nothing is indexed while "Require Face ID" is on,
/// because search results would show merchants without unlocking DayLedger.
@MainActor
final class SpotlightIndexer {
    static let shared = SpotlightIndexer()

    /// Where `AppSettings` keeps "Require Face ID" and the hidden regular payments. Read here
    /// straight from the preferences, because indexing follows a bank sync, which has no settings.
    static let appLockKey = "settings.appLock"
    static let hiddenRegularPaymentsKey = "settings.hiddenRegularPayments"
    /// How much history merchants and regular payments are found in (as on Today and the widget).
    static let historyDays = 400

    private let index: SearchIndexing
    private let isSampleData: @MainActor () -> Bool
    /// What the index holds, as far as this launch knows. Nil: unknown.
    private(set) var indexed: [SpotlightEntry]?
    private var work: Task<Void, Never>?

    init(index: SearchIndexing = SystemSearchIndex(), isSampleData: @escaping @MainActor () -> Bool = { SampleDataMode.isActive() }) {
        self.index = index
        self.isSampleData = isSampleData
    }

    /// Whether this bank's transactions are the user's own.
    static func isIndexed(_ bank: BankService) -> Bool {
        !(bank is MockBankService)
    }

    /// The bank sync's hook: its transactions were stored.
    func transactionsDidSync(in repository: TransactionRepository, bank: BankService, defaults: UserDefaults, now: Date = Date()) {
        guard Self.isIndexed(bank) else { return }
        enqueue { await $0.update(repository: repository, defaults: defaults, now: now) }
    }

    /// The bank sync was reset ("Delete all my data"): nothing of it may stay in search.
    func transactionsWereReset(bank: BankService) {
        guard Self.isIndexed(bank) else { return }
        enqueue { await $0.removeAll() }
    }

    /// Waits for the updates asked for so far.
    func waitUntilIdle() async {
        await work?.value
    }

    /// Brings the index in step with the stored transactions. Does nothing when it already is.
    func update(repository: TransactionRepository, defaults: UserDefaults, now: Date = Date(), calendar: Calendar = .current) async {
        let wanted = isSampleData() || defaults.bool(forKey: Self.appLockKey)
            ? []
            : Self.entries(repository: repository, defaults: defaults, now: now, calendar: calendar)
        await replace(with: wanted)
    }

    func removeAll() async {
        indexed = nil
        await replace(with: [])
    }

    /// The items for what `repository` holds, leaving out regular payments the user hid.
    static func entries(repository: TransactionRepository, defaults: UserDefaults, now: Date, calendar: Calendar = .current) -> [SpotlightEntry] {
        guard let start = calendar.date(byAdding: .day, value: -historyDays, to: calendar.startOfDay(for: now)) else { return [] }
        let transactions = repository.transactions(from: start, to: now.addingTimeInterval(86_400))
        let hidden = Set(defaults.stringArray(forKey: hiddenRegularPaymentsKey) ?? [])
        let recurring = RecurringPaymentDetector.detect(in: transactions, now: now, calendar: calendar)
            .filter { !hidden.contains($0.id) }
        return SpotlightCatalog.entries(transactions: transactions, recurring: recurring)
    }

    private func replace(with wanted: [SpotlightEntry]) async {
        guard wanted != indexed else { return }
        do {
            try await index.replace(domain: SpotlightCatalog.domain, with: wanted)
            indexed = wanted
        } catch {
            // Tried again after the next sync.
            indexed = nil
        }
    }

    /// One update at a time, in the order asked for.
    private func enqueue(_ job: @escaping @MainActor (SpotlightIndexer) async -> Void) {
        let earlier = work
        work = Task { [weak self] in
            await earlier?.value
            guard let self else { return }
            await job(self)
        }
    }
}
