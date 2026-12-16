import OSLog
import Foundation
import Observation
import SharedModels

/// Every cached transaction, newest first, grouped by day, with search, filter chips (category,
/// amount and period, each with presets or a custom range), the last few searches, how many
/// payments are waiting in the category review, and Select mode for changing many at once.
@MainActor
@Observable
final class HistoryViewModel {
    struct Day: Identifiable, Equatable {
        var day: Date
        var transactions: [BankTransaction]
        var id: Date { day }
        /// Net spend that day (refunds reduce it; transfers and income don't count).
        var spentMinor: Int { SpendingCalculator.netSpendMinor(transactions) }
    }

    var search = "" {
        didSet { if search != oldValue { reload() } }
    }
    var category: SpendCategory? {
        didSet { if category != oldValue { reload() } }
    }
    var tag: TransactionTag? { didSet { if tag != oldValue { reload() } } }
    /// A preset amount band. Choosing one replaces a custom amount range.
    var amountRange: HistoryAmountRange? {
        didSet {
            guard amountRange != oldValue else { return }
            // Clearing the custom range reloads by itself.
            if amountRange != nil, customAmountRange != nil { customAmountRange = nil } else { reload() }
        }
    }
    /// A preset period. Choosing one replaces a custom period.
    var dateRange: HistoryDateRange? {
        didSet {
            guard dateRange != oldValue else { return }
            if dateRange != nil, customDateRange != nil { customDateRange = nil } else { reload() }
        }
    }
    /// An amount range the user typed. Setting one replaces the preset band.
    var customAmountRange: HistoryCustomAmountRange? {
        didSet {
            guard customAmountRange != oldValue else { return }
            if customAmountRange != nil, amountRange != nil { amountRange = nil } else { reload() }
        }
    }
    /// A period the user picked. Setting one replaces the preset period.
    var customDateRange: HistoryCustomDateRange? {
        didSet {
            guard customDateRange != oldValue else { return }
            if customDateRange != nil, dateRange != nil { dateRange = nil } else { reload() }
        }
    }
    private(set) var days: [Day] = []
    /// More transactions match than are shown (the list is capped).
    private(set) var isTruncated = false
    /// The last few searches, newest first.
    private(set) var recentSearches: [String]
    /// Payments waiting in the category review (at most `CategoryReviewQueue.limit`).
    private(set) var reviewCount = 0

    static let limit = 500
    /// With no search or filter, the list is read in pages of this many months, newest first: the
    /// first page when the screen opens, the next as the user nears the end.
    static let pageMonths = 3
    /// The unfiltered list starts here (moved back a page at a time by `loadMore()`). Kept across
    /// reloads, so coming back from a payment doesn't shorten the list under the user.
    private(set) var loadedFrom: Date?
    /// Older payments exist before `loadedFrom` (the unfiltered list can grow).
    private(set) var hasMore = false
    private static let signposter = OSSignposter(subsystem: "app.dayledger", category: "History")
    /// The most rows read when an amount or period chip is set (those are checked in memory).
    private static let filteredFetchLimit = 100_000

    let repository: TransactionRepository
    private let calendar: Calendar
    private let recentStore: RecentSearchStore
    private let reviewSkips: ReviewSkipStore
    private let now: () -> Date
    @ObservationIgnored private let feedback: @MainActor (FeedbackEvent) -> Void

    init(repository: TransactionRepository, calendar: Calendar = .current,
         recentStore: RecentSearchStore? = nil, reviewSkips: ReviewSkipStore? = nil,
         now: @escaping () -> Date = Date.init,
         feedback: @escaping @MainActor (FeedbackEvent) -> Void = { Haptics.play($0) }) {
        let recentStore = recentStore ?? .current()
        self.repository = repository
        self.calendar = calendar
        self.recentStore = recentStore
        self.reviewSkips = reviewSkips ?? .current()
        self.now = now
        self.feedback = feedback
        recentSearches = recentStore.load().terms
    }

    /// The preset chips that are set.
    var filter: HistoryFilter {
        HistoryFilter(category: category, amount: amountRange, dates: dateRange, tag: tag)
    }

    /// The custom ranges that are set.
    var customFilter: HistoryCustomFilter {
        HistoryCustomFilter(amount: customAmountRange, dates: customDateRange)
    }

    /// A chip is set, with a preset or a custom range.
    var hasActiveFilters: Bool { filter.isActive || customFilter.isActive }

    /// What the amount chip shows. Nil: any amount.
    var amountFilterName: String? {
        customAmountRange?.displayName ?? amountRange?.displayName
    }

    /// What the date chip shows. Nil: any date.
    var dateFilterName: String? {
        customDateRange?.displayName(calendar: calendar) ?? dateRange?.displayName
    }

    /// No search and no chip: the list is paged by date instead of cut at `limit`.
    var isPaged: Bool {
        search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !hasActiveFilters
    }

    func reload() {
        let signpost = Self.signposter.beginInterval("HistoryLoad", id: Self.signposter.makeSignpostID())
        defer { Self.signposter.endInterval("HistoryLoad", signpost) }
        let transactions: [BankTransaction]
        let custom = customFilter
        if isPaged {
            var from = loadedFrom ?? firstPageStart()
            var page = repository.transactions(from: from, to: .distantFuture)
            let earliest = repository.earliestTransactionDate()
            // Nothing in the last few months but older payments exist: start the list at those.
            if page.isEmpty, let earliest, earliest < from {
                from = calendar.startOfDay(for: earliest)
                page = repository.transactions(from: from, to: .distantFuture)
            }
            loadedFrom = from
            transactions = page
            hasMore = earliest.map { $0 < from } ?? false
            isTruncated = false
            group(transactions)
            return
        }
        hasMore = false
        if amountRange == nil, dateRange == nil, tag == nil, !custom.isActive {
            transactions = repository.history(matching: search, category: category, limit: Self.limit + 1)
        } else {
            let candidates = repository.history(matching: search, category: category, limit: Self.filteredFetchLimit)
            let passed = custom.apply(to: filter.apply(to: candidates, now: now(), calendar: calendar), calendar: calendar)
            transactions = Array(passed.prefix(Self.limit + 1))
        }
        isTruncated = transactions.count > Self.limit
        group(Array(transactions.prefix(Self.limit)))
    }

    /// The next page of older payments, when the user nears the end of the unfiltered list.
    func loadMore() {
        guard isPaged, hasMore, var from = loadedFrom else { return }
        let shownBefore = shownIDs.count
        // Months with no payments add nothing: keep going back until something older shows.
        repeat {
            from = calendar.date(byAdding: .month, value: -Self.pageMonths, to: from) ?? from
            loadedFrom = from
            reload()
        } while hasMore && shownIDs.count == shownBefore
    }

    /// The start of the first page: the same day `pageMonths` months ago.
    private func firstPageStart() -> Date {
        let today = calendar.startOfDay(for: now())
        return calendar.date(byAdding: .month, value: -Self.pageMonths, to: today) ?? today
    }

    private func group(_ transactions: [BankTransaction]) {
        var grouped: [Day] = []
        for transaction in transactions {
            let day = calendar.startOfDay(for: transaction.timestamp)
            if grouped.last?.day == day {
                grouped[grouped.count - 1].transactions.append(transaction)
            } else {
                grouped.append(Day(day: day, transactions: [transaction]))
            }
        }
        days = grouped
        // A payment that is no longer shown can't stay picked.
        selection.keepOnly(shown: shownIDs)
    }

    var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || hasActiveFilters
    }

    /// Turns every chip off (the search text stays).
    func clearFilters() {
        category = nil
        amountRange = nil
        dateRange = nil
        customAmountRange = nil
        customDateRange = nil
        tag = nil
    }

    // MARK: Category review

    /// Counts the payments waiting in the category review (when the screen appears, and after
    /// a review).
    func reloadReviewCount() {
        reviewCount = ReviewQueueModel.waiting(in: repository, skips: reviewSkips, now: now(), calendar: calendar).count
    }

    /// A review of the payments waiting now. After each category it changes, the widget and
    /// sync are scheduled and `onChange` runs (for the screens the caller shows).
    func makeReviewQueue(onChange: (@MainActor () -> Void)? = nil) -> ReviewQueueModel {
        let whenChanged: @MainActor () -> Void = {
            CategoryReview.categoriesChanged()
            onChange?()
        }
        return ReviewQueueModel(repository: repository, skips: reviewSkips, calendar: calendar, now: now, onChange: whenChanged)
    }

    // MARK: Select and change many

    /// Select mode: tapping a row picks it instead of opening it. Leaving it clears the picks.
    var isSelecting = false {
        didSet {
            guard isSelecting != oldValue else { return }
            if isSelecting { bulkSummary = nil } else { selection.removeAll() }
        }
    }
    /// The payments picked in Select mode (only ever ones that are shown).
    private(set) var selection = BulkSelection()
    /// What the last change to many payments did ("12 payments moved to Groceries"), until
    /// Select is tapped again.
    private(set) var bulkSummary: String?
    var bulkError: UserFacingError?

    /// The ids of the payments shown, in order.
    var shownIDs: [String] { days.flatMap { $0.transactions.map(\.id) } }

    var allShownSelected: Bool { selection.containsAll(shownIDs) }

    func toggleSelection(of id: String) {
        selection.toggle(id)
    }

    /// "Select all shown", or "Deselect all" when they all are.
    func toggleSelectAllShown() {
        selection.toggleAll(shownIDs)
    }

    /// Gives every picked payment `category`, as a payment's own page does, and, if
    /// `includingFuturePayments`, makes it the rule for new payments from their merchants (the
    /// payments already there from those merchants keep their category). Then leaves Select mode,
    /// taps once and says what changed. `onChange` refreshes other screens and syncs.
    func setCategoryForSelection(_ category: SpendCategory, includingFuturePayments: Bool,
                                 onChange: @MainActor () -> Void = {}) {
        let shown = days.flatMap(\.transactions)
        let ids = selection.picked(from: shown).map(\.id)
        guard !ids.isEmpty else { return }
        do {
            try repository.setUserCategory(category, forTransactionIDs: ids)
        } catch {
            bulkError = UserFacingError(title: String(localized: "Couldn't change the category"),
                                        message: error.localizedDescription, action: .none)
            return
        }
        if includingFuturePayments {
            for merchant in selection.merchants(from: shown) {
                repository.rules?.set(category, for: merchant)
            }
        }
        finishBulkChange(summary: String(localized: "\(ids.count) payments moved to \(category.displayName)"),
                         onChange: onChange)
    }

    /// Counts the picked payments in spending and budgets, or leaves them out, as the switch on a
    /// payment's own page does (its note is kept).
    func setCountsAsSpendingForSelection(_ counts: Bool, onChange: @MainActor () -> Void = {}) {
        let picked = selection.picked(from: days.flatMap(\.transactions))
        guard !picked.isEmpty else { return }
        do {
            for transaction in picked where transaction.isExcludedFromSpending == counts {
                try repository.setNote(transaction.note, excludedFromSpending: !counts, forTransactionID: transaction.id)
            }
        } catch {
            // Those already saved stay saved: show them, then say what went wrong.
            reload()
            onChange()
            bulkError = UserFacingError(title: String(localized: "Couldn't save the change"),
                                        message: error.localizedDescription, action: .none)
            return
        }
        let summary = counts
            ? String(localized: "\(picked.count) payments counted in spending")
            : String(localized: "\(picked.count) payments left out of spending")
        finishBulkChange(summary: summary, onChange: onChange)
    }

    private func finishBulkChange(summary: String, onChange: @MainActor () -> Void) {
        isSelecting = false
        reload()
        reloadReviewCount()
        // The widget, calendar and cloud sync, as after the category review.
        CategoryReview.categoriesChanged()
        onChange()
        // One tap for the lot (the rows' own taps are folded into it by the throttle).
        feedback(.categoryChanged)
        bulkSummary = summary
    }

    /// Remembers the current search (when Search is pressed, or a result is opened).
    func rememberSearch() {
        var recent = RecentSearches(recentSearches)
        recent.add(search)
        save(recent)
    }

    func clearRecentSearches() {
        save(RecentSearches())
    }

    private func save(_ recent: RecentSearches) {
        guard recent.terms != recentSearches else { return }
        recentSearches = recent.terms
        recentStore.save(recent)
    }
}

/// One transaction, and changing its category.
@MainActor
@Observable
final class TransactionDetailModel {
    private(set) var transaction: BankTransaction
    /// Other transactions from the same merchant (offered "also change these" when the category
    /// is changed, whatever their category is now).
    private(set) var sameMerchantCount = 0
    /// Payments to the same merchant, for the same amount, within a day: possibly taken twice.
    private(set) var possibleDuplicates: [BankTransaction] = []
    /// How often this merchant has been paid, and when before this.
    private(set) var merchantHistory = MerchantHistory(paymentCount: 0, previousPayment: nil)
    var error: UserFacingError?

    let repository: TransactionRepository
    /// Called after a change is saved (to refresh other screens and sync).
    let onChange: @MainActor () -> Void

    init(transaction: BankTransaction, repository: TransactionRepository, onChange: @escaping @MainActor () -> Void) {
        self.transaction = repository.parentTransaction(of: transaction) // A split payment's part opens the payment.
        self.repository = repository
        self.onChange = onChange
        countSameMerchant()
        findPossibleDuplicates()
    }

    private func findPossibleDuplicates() {
        let window = DuplicateChargeDetector.window
        let nearby = repository.wholePayments(from: transaction.timestamp.addingTimeInterval(-window),
                                             to: transaction.timestamp.addingTimeInterval(window))
        possibleDuplicates = DuplicateChargeDetector.possibleDuplicates(of: transaction, among: nearby)
    }

    var isCategoryChosenByUser: Bool { transaction.userCategory != nil }

    /// Sets the category of this transaction and, if `includingSameMerchant`, of every other
    /// transaction from the same merchant. Nil goes back to the automatic category.
    func setCategory(_ category: SpendCategory?, includingSameMerchant: Bool) {
        var before = [transaction]
        if includingSameMerchant {
            before += repository.otherTransactions(sameMerchantAs: transaction)
        }
        let ids = before.map(\.id)
        let merchant = transaction.merchant
        let previousRule = repository.rules?.category(for: merchant)
        do {
            try repository.setUserCategory(category, forTransactionIDs: ids)
            // "All of this merchant's transactions": new ones too.
            if includingSameMerchant {
                repository.rules?.set(category, for: transaction.merchant)
            }
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't change the category"),
                                         message: error.localizedDescription, action: .none)
            return
        }
        if let updated = repository.transaction(id: transaction.id) {
            transaction = updated
        }
        countSameMerchant()
        onChange()
        UndoCenter.shared.offer(String(localized: "Category changed")) { [weak self] in
            self?.undoCategoryChange(before: before, rule: includingSameMerchant ? (merchant: merchant, category: previousRule) : nil)
        }
    }

    /// Puts the categories back exactly as they were, and the merchant's rule when it changed.
    func undoCategoryChange(before: [BankTransaction], rule: (merchant: String, category: SpendCategory?)?) {
        do {
            try repository.restoreCategories(from: before)
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't undo the change"),
                                         message: error.localizedDescription, action: .none)
            return
        }
        if let rule {
            repository.rules?.set(rule.category, for: rule.merchant)
        }
        if let updated = repository.transaction(id: transaction.id) {
            transaction = updated
        }
        countSameMerchant()
        onChange()
    }

    /// Whether this transaction counts towards spending and budgets.
    var countsAsSpending: Bool { !transaction.isExcludedFromSpending }

    /// Saves the note (blank removes it).
    func saveNote(_ note: String) {
        save(note: note, excluded: transaction.isExcludedFromSpending)
    }

    func setCountsAsSpending(_ counts: Bool) {
        save(note: transaction.note, excluded: !counts)
    }

    private func save(note: String?, excluded: Bool) {
        let before = transaction
        do {
            try repository.setNote(note, excludedFromSpending: excluded, forTransactionID: transaction.id)
        } catch {
            self.error = UserFacingError(title: String(localized: "Couldn't save the change"),
                                         message: error.localizedDescription, action: .none)
            return
        }
        if let updated = repository.transaction(id: transaction.id) {
            transaction = updated
        }
        if transaction != before { onChange() }
    }

    private func countSameMerchant() {
        let others = repository.otherTransactions(sameMerchantAs: transaction)
        sameMerchantCount = others.count
        merchantHistory = SpendingInsights.merchantHistory(of: transaction, others: others)
    }
}
