import Foundation
import Observation
import SharedModels

/// Every cached transaction, newest first, grouped by day, with search and a category filter.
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
    private(set) var days: [Day] = []
    /// More transactions match than are shown (the list is capped).
    private(set) var isTruncated = false

    static let limit = 500

    private let repository: TransactionRepository
    private let calendar: Calendar

    init(repository: TransactionRepository, calendar: Calendar = .current) {
        self.repository = repository
        self.calendar = calendar
    }

    func reload() {
        let transactions = repository.history(matching: search, category: category, limit: Self.limit + 1)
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
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || category != nil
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
