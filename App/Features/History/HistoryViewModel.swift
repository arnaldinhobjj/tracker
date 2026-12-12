import Foundation
import Observation
import SharedModels

/// Every cached transaction, newest first, grouped by day, with search, filter chips (category,
/// amount and period) and the last few searches.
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
    var amountRange: HistoryAmountRange? {
        didSet { if amountRange != oldValue { reload() } }
    }
    var dateRange: HistoryDateRange? {
        didSet { if dateRange != oldValue { reload() } }
    }
    private(set) var days: [Day] = []
    /// More transactions match than are shown (the list is capped).
    private(set) var isTruncated = false
    /// The last few searches, newest first.
    private(set) var recentSearches: [String]

    static let limit = 500
    /// The most rows read when an amount or period chip is set (those are checked in memory).
    private static let filteredFetchLimit = 100_000

    private let repository: TransactionRepository
    private let calendar: Calendar
    private let recentStore: RecentSearchStore
    private let now: () -> Date

    init(repository: TransactionRepository, calendar: Calendar = .current,
         recentStore: RecentSearchStore? = nil, now: @escaping () -> Date = Date.init) {
        let recentStore = recentStore ?? .current()
        self.repository = repository
        self.calendar = calendar
        self.recentStore = recentStore
        self.now = now
        recentSearches = recentStore.load().terms
    }

    /// The chips that are set.
    var filter: HistoryFilter {
        HistoryFilter(category: category, amount: amountRange, dates: dateRange)
    }

    func reload() {
        let transactions: [BankTransaction]
        if amountRange == nil, dateRange == nil {
            transactions = repository.history(matching: search, category: category, limit: Self.limit + 1)
        } else {
            let candidates = repository.history(matching: search, category: category, limit: Self.filteredFetchLimit)
            transactions = Array(filter.apply(to: candidates, now: now(), calendar: calendar).prefix(Self.limit + 1))
        }
        isTruncated = transactions.count > Self.limit
        var grouped: [Day] = []
        for transaction in transactions.prefix(Self.limit) {
            let day = calendar.startOfDay(for: transaction.timestamp)
            if grouped.last?.day == day {
                grouped[grouped.count - 1].transactions.append(transaction)
            } else {
                grouped.append(Day(day: day, transactions: [transaction]))
            }
        }
        days = grouped
    }

    var isFiltering: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filter.isActive
    }

    /// Turns every chip off (the search text stays).
    func clearFilters() {
        category = nil
        amountRange = nil
        dateRange = nil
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
    private let onChange: @MainActor () -> Void

    init(transaction: BankTransaction, repository: TransactionRepository, onChange: @escaping @MainActor () -> Void) {
        self.transaction = transaction
        self.repository = repository
        self.onChange = onChange
        countSameMerchant()
        findPossibleDuplicates()
    }

    private func findPossibleDuplicates() {
        let window = DuplicateChargeDetector.window
        let nearby = repository.transactions(from: transaction.timestamp.addingTimeInterval(-window),
                                             to: transaction.timestamp.addingTimeInterval(window))
        possibleDuplicates = DuplicateChargeDetector.possibleDuplicates(of: transaction, among: nearby)
    }

    var isCategoryChosenByUser: Bool { transaction.userCategory != nil }

    /// Sets the category of this transaction and, if `includingSameMerchant`, of every other
    /// transaction from the same merchant. Nil goes back to the automatic category.
    func setCategory(_ category: SpendCategory?, includingSameMerchant: Bool) {
        var ids = [transaction.id]
        if includingSameMerchant {
            ids += repository.otherTransactions(sameMerchantAs: transaction).map(\.id)
        }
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
