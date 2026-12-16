import AccountKit
import BankKit
import Foundation
import SharedModels
import SwiftData

/// Reads and writes cached transactions. Runs on the main actor with the main context;
/// the data set (weeks of transactions) is small enough for that.
@MainActor
final class TransactionRepository {
    // Keep the container alive: a ModelContext does not retain it.
    private let container: ModelContainer
    private let context: ModelContext

    /// Called with transactions this device removed (pending ones replaced when they settle),
    /// so cloud sync can delete them from the account too.
    var onDeleted: (@MainActor ([BankTransaction]) -> Void)?
    /// Merchants the user always puts in a category: applied to new transactions.
    var rules: MerchantCategoryRules?
    /// Accounts the user left out of spending (set when the app starts). Every list read below
    /// applies it, so their payments are listed but don't count (`AccountScope`). Single payments
    /// read by id are left as stored, so a payment's page shows its own switch as the user set it.
    var accountScope: () -> AccountScope = { AccountScope() }

    init(container: ModelContainer) {
        self.container = container
        context = container.mainContext
    }

    /// Payments in `[start, end)`, newest first. A split payment is read as its parts, here and in
    /// every other read for spending (`history`, `transaction(id:)`, `transactions(merchant:since:)`,
    /// `allPayments`), so totals, budgets, charts, widgets and exports count each part on its own.
    func transactions(from start: Date, to end: Date) -> [BankTransaction] {
        let descriptor = FetchDescriptor<StoredTransaction>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        return scoped(((try? context.fetch(descriptor)) ?? []).flatMap(\.payments))
    }

    /// Payments in `[start, end)` as the bank charged them, split or not (duplicate charges are
    /// about charges, not how the user shared one out).
    func wholePayments(from start: Date, to end: Date) -> [BankTransaction] {
        let descriptor = FetchDescriptor<StoredTransaction>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp < end },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        return scoped(((try? context.fetch(descriptor)) ?? []).map(\.domain))
    }

    /// Every payment, with split payments read as their parts (for exports). Cloud sync and
    /// imports use `allStored()`, which has each payment once, as the bank sent it.
    func allPayments() -> [BankTransaction] {
        scoped(allStored().flatMap(\.payments))
    }

    /// The payments as spending should see them: those from left-out accounts don't count.
    private func scoped(_ payments: [BankTransaction]) -> [BankTransaction] {
        let scope = accountScope()
        guard !scope.excludedAccountIDs.isEmpty else { return payments }
        return payments.map(scope.applied(to:))
    }

    func transactions(on day: Date, calendar: Calendar = .current) -> [BankTransaction] {
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return transactions(from: start, to: end)
    }

    /// When the oldest cached transaction happened (DayLedger knows nothing before it).
    func earliestTransactionDate() -> Date? {
        var descriptor = FetchDescriptor<StoredTransaction>(sortBy: [SortDescriptor(\.timestamp)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.timestamp
    }

    func latestUpdate() -> Date? {
        var descriptor = FetchDescriptor<StoredTransaction>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.updatedAt
    }

    /// Upserts fetched transactions. Pending transactions for refreshed accounts are replaced
    /// wholesale, because banks drop a pending item (and issue a new ID) when it settles.
    func apply(_ fetched: [BankTransaction], refreshedAccountIDs: Set<String>, now: Date = Date()) throws {
        // What the user changed on pending payments, so the settled payment (a new ID) keeps it.
        var editsForPending: [PendingKey: UserEdits] = [:]
        if !refreshedAccountIDs.isEmpty {
            let accountIDs = Array(refreshedAccountIDs)
            let stalePending = FetchDescriptor<StoredTransaction>(
                predicate: #Predicate { $0.isPending && !$0.isManual && accountIDs.contains($0.accountID) }
            )
            var removed: [BankTransaction] = []
            for item in try context.fetch(stalePending) {
                let edits = UserEdits(item)
                if !edits.isEmpty {
                    editsForPending[PendingKey(item.domain)] = edits
                }
                removed.append(item.domain)
                context.delete(item)
            }
            try context.save()
            if !removed.isEmpty { onDeleted?(removed) }
        }

        let ids = fetched.map(\.id)
        let existing = try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { ids.contains($0.id) }))
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        for var transaction in fetched {
            if let stored = byID[transaction.id] {
                // A payment the user added is theirs alone: a bank never overwrites it.
                if stored.isManual { continue }
                // The bank doesn't know about the user's category, note or exclusion: keep them.
                UserEdits(stored).apply(to: &transaction)
                // A split stays while the amount does; a new amount no longer adds up.
                if let split = stored.split {
                    stored.split = split.afterBankUpdate(oldAmountMinor: stored.amountMinor, newAmountMinor: transaction.amountMinor)
                }
                stored.update(from: transaction, at: now)
            } else {
                let carried = editsForPending[PendingKey(transaction)]
                if let edits = carried {
                    edits.apply(to: &transaction)
                } else if let category = rules?.category(for: transaction.merchant), Self.canTakeRule(transaction) {
                    // As if the user had chosen it: kept on refresh and synced like any choice.
                    transaction.userCategory = category
                    transaction.category = category
                }
                let stored = StoredTransaction(transaction, updatedAt: now)
                // The settled payment has the pending one's amount (that's how it was found), so its split still adds up.
                stored.splitData = carried?.splitData
                context.insert(stored)
                byID[transaction.id] = stored
            }
        }
        try context.save()
    }

    /// Income and transfers keep their own categories: a rule is about where money is spent.
    static func canTakeRule(_ transaction: BankTransaction) -> Bool {
        transaction.direction == .debit && transaction.category != .transfer
    }

    /// What the user changed on a transaction that the bank doesn't know about.
    private struct UserEdits {
        var category: SpendCategory?
        var note: String?
        var isExcludedFromSpending: Bool
        /// The split, kept on the row itself (`StoredTransaction.splitData`), not on the payment.
        var splitData: Data?

        init(_ stored: StoredTransaction) {
            category = stored.userCategoryRaw.flatMap(SpendCategory.init(rawValue:))
            note = stored.note
            isExcludedFromSpending = stored.isExcludedFromSpending
            splitData = stored.splitData
        }

        var isEmpty: Bool { category == nil && note == nil && !isExcludedFromSpending && splitData == nil }

        func apply(to transaction: inout BankTransaction) {
            if let category {
                transaction.userCategory = category
                transaction.category = category
            }
            transaction.note = note
            transaction.isExcludedFromSpending = isExcludedFromSpending
        }
    }

    /// Identifies a payment across its pending and settled versions (which have different IDs).
    private struct PendingKey: Hashable {
        let accountID: String
        let merchant: String
        let amountMinor: Int
        let direction: TransactionDirection

        init(_ transaction: BankTransaction) {
            accountID = transaction.accountID
            merchant = transaction.merchant
            amountMinor = transaction.amountMinor
            direction = transaction.direction
        }
    }

    /// Every cached transaction and every deletion still waiting to reach the cloud.
    func deleteAll() throws {
        try context.delete(model: StoredTransaction.self)
        try context.delete(model: StoredPendingDeletion.self)
        try context.save()
    }

    // MARK: History

    /// Transactions newest first, optionally only those matching `search` (merchant, bank
    /// description or category name, ignoring case and accents) and `category`. At most `limit`.
    /// A split payment is listed as its parts, each found by its own category.
    func history(matching search: String = "", category: SpendCategory? = nil, limit: Int = 500) -> [BankTransaction] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        var descriptor = FetchDescriptor<StoredTransaction>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        if let raw = category?.rawValue {
            // A split payment's parts have categories of their own: checked once read.
            descriptor.predicate = #Predicate { $0.categoryRaw == raw || $0.splitData != nil }
        }
        if query.isEmpty, category == nil {
            descriptor.fetchLimit = limit
            return scoped(Array(((try? context.fetch(descriptor)) ?? []).flatMap(\.payments).prefix(limit)))
        }
        // Filtered in memory: #Predicate can't fold accents, and a few thousand rows are quick.
        let matches = ((try? context.fetch(descriptor)) ?? []).lazy.flatMap(\.payments)
            .filter { category == nil || $0.category == category }
            .filter { query.isEmpty || Self.matches($0, query) }
        return scoped(Array(matches.prefix(limit)))
    }

    /// Text in the merchant (as the bank names it or as the user renamed it), statement, category or note, or an amount ("12.99", ">50").
    nonisolated static func matches(_ transaction: BankTransaction, _ query: String) -> Bool {
        if let amount = AmountQuery(query) {
            // "12" could be part of a name too; ">50" only means an amount.
            if amount.matches(transaction) { return true }
            if amount.comparison != .equal { return false }
        }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return MerchantRenames.current.merchantMatches(transaction.merchant, query: query)
            || transaction.rawDescription.range(of: query, options: options) != nil
            || transaction.category.displayName.range(of: query, options: options) != nil
            || transaction.note?.range(of: query, options: options) != nil
    }

    /// The payment with this id, or the part of a split payment with a part's id (nil once the
    /// payment isn't split that way any more).
    func transaction(id: String) -> BankTransaction? {
        if let parentID = TransactionSplit.parentID(ofPartID: id) {
            return stored(id: parentID)?.payments.first { $0.id == id }
        }
        return stored(id: id)?.domain
    }

    /// The payment a part came from, or the payment itself (what a part's row opens).
    func parentTransaction(of transaction: BankTransaction) -> BankTransaction {
        guard let parentID = TransactionSplit.parentID(ofPartID: transaction.id) else { return transaction }
        return stored(id: parentID)?.domain ?? transaction
    }

    private func stored(id: String) -> StoredTransaction? {
        var descriptor = FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }

    /// Other transactions from the same merchant (for "change them all too").
    func otherTransactions(sameMerchantAs transaction: BankTransaction) -> [BankTransaction] {
        let merchant = transaction.merchant
        let id = transaction.id
        let descriptor = FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.merchant == merchant && $0.id != id })
        return scoped(((try? context.fetch(descriptor)) ?? []).map(\.domain))
    }

    /// Every transaction from this merchant (as the bank names it) since `start`, newest first.
    func transactions(merchant: String, since start: Date) -> [BankTransaction] {
        let descriptor = FetchDescriptor<StoredTransaction>(
            predicate: #Predicate { $0.merchant == merchant && $0.timestamp >= start },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        return scoped(((try? context.fetch(descriptor)) ?? []).flatMap(\.payments))
    }

    /// Sets the category the user chose for these transactions, or with nil goes back to the
    /// automatic category. The change syncs to the account like any other edit.
    /// A part's id changes that part of its split payment (nil leaves a part as it is: a part has no
    /// automatic category).
    func setUserCategory(_ category: SpendCategory?, forTransactionIDs ids: [String], now: Date = Date()) throws {
        guard !ids.isEmpty else { return }
        let partIDs = ids.filter(TransactionSplit.isPartID)
        if let category, !partIDs.isEmpty {
            setPartCategories(partIDs.map { ($0, category) }, now: now)
        }
        for item in try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { ids.contains($0.id) })) {
            if let category {
                item.userCategoryRaw = category.rawValue
                item.categoryRaw = category.rawValue
            } else if item.userCategoryRaw != nil {
                item.userCategoryRaw = nil
                // The bank's own classification isn't kept; the next refresh of this transaction
                // restores it exactly.
                item.categoryRaw = TransactionCategoriser.categorise(
                    bankCategory: item.bankCategory, classification: [], merchant: item.merchant,
                    direction: TransactionDirection(rawValue: item.directionRaw) ?? .debit
                ).rawValue
            } else {
                continue
            }
            item.updatedAt = now
            item.needsCloudPush = true
        }
        try context.save()
    }

    /// Puts transactions' categories back exactly as these copies have them: the category shown
    /// and whether the user chose it. For undoing a category change, where going "back to
    /// automatic" would sort the payment again and could land somewhere else. The change syncs
    /// like any other edit.
    func restoreCategories(from transactions: [BankTransaction], now: Date = Date()) throws {
        let parts = transactions.filter { TransactionSplit.isPartID($0.id) }
        if !parts.isEmpty {
            setPartCategories(parts.map { ($0.id, $0.category) }, now: now)
            try context.save()
        }
        let before = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ids = Array(before.keys)
        guard !ids.isEmpty else { return }
        for item in try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { ids.contains($0.id) })) {
            guard let transaction = before[item.id] else { continue }
            item.userCategoryRaw = transaction.userCategory?.rawValue
            item.categoryRaw = transaction.category.rawValue
            item.updatedAt = now
            item.needsCloudPush = true
        }
        try context.save()
    }

    /// Moves transactions sorted by an earlier version into the categories added since
    /// (Subscriptions, Car, Home), for example Netflix from Entertainment to Subscriptions. Only
    /// automatic categories change: anything the user chose is kept. The change syncs like an
    /// edit, so other devices agree. Returns how many changed.
    @discardableResult
    func sortIntoNewerCategories(now: Date = Date()) throws -> Int {
        let automatic = try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.userCategoryRaw == nil }))
        var changed = 0
        for item in automatic {
            guard let category = TransactionCategoriser.newerCategory(for: item.domain) else { continue }
            item.categoryRaw = category.rawValue
            item.updatedAt = now
            item.needsCloudPush = true
            changed += 1
        }
        if changed > 0 { try context.save() }
        return changed
    }

    /// Saves the user's note (blank removes it) and whether the transaction counts as spending.
    /// The change syncs like any other edit.
    func setNote(_ note: String?, excludedFromSpending: Bool, forTransactionID id: String, now: Date = Date()) throws {
        guard let item = stored(id: id) else { return }
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let newNote = (trimmed?.isEmpty ?? true) ? nil : trimmed
        guard item.note != newNote || item.isExcludedFromSpending != excludedFromSpending else { return }
        item.note = newNote
        item.isExcludedFromSpending = excludedFromSpending
        item.updatedAt = now
        item.needsCloudPush = true
        try context.save()
    }

    // MARK: Split payments

    /// How a payment is split (or the note that a bank update removed its split); nil when it isn't.
    func split(forTransactionID id: String) -> TransactionSplit? {
        stored(id: id)?.split
    }

    /// Splits a payment into these parts, or with nil puts it back together (and dismisses the note
    /// of a split a bank update removed). Parts that don't add up to the payment are refused. The
    /// change syncs like any other edit. Returns whether anything changed.
    @discardableResult
    func setSplit(_ split: TransactionSplit?, forTransactionID id: String, now: Date = Date()) throws -> Bool {
        guard let item = stored(id: id) else { return false }
        if let split {
            guard TransactionSplit.canSplit(item.domain), split.isValid(totalMinor: item.amountMinor) else { return false }
        }
        guard item.split != split else { return false }
        item.split = split
        item.updatedAt = now
        item.needsCloudPush = true
        try context.save()
        return true
    }

    /// Changes the categories of parts (by part id) of split payments. Saved by the caller.
    private func setPartCategories(_ changes: [(String, SpendCategory)], now: Date) {
        for (id, category) in changes {
            guard let parentID = TransactionSplit.parentID(ofPartID: id), let number = TransactionSplit.partNumber(ofPartID: id),
                  let item = stored(id: parentID), let split = item.split else { continue }
            let changed = split.settingCategory(category, ofPart: number)
            guard changed != split else { continue }
            item.split = changed
            item.updatedAt = now
            item.needsCloudPush = true
        }
    }

    // MARK: Manual payments

    /// Adds a payment the user typed in, or saves their changes to one they added earlier. It
    /// counts in spending and syncs like a bank transaction; bank refreshes leave it alone.
    func saveManualPayment(_ transaction: BankTransaction, now: Date = Date()) throws {
        // Bank transactions come only from a refresh (`apply`); a part is saved through its payment.
        guard transaction.isManual, !TransactionSplit.isPartID(transaction.id) else { return }
        if let item = stored(id: transaction.id) {
            guard item.isManual else { return }
            if let split = item.split {
                item.split = split.afterBankUpdate(oldAmountMinor: item.amountMinor, newAmountMinor: transaction.amountMinor)
            }
            item.update(from: transaction, at: now)
        } else {
            context.insert(StoredTransaction(transaction, updatedAt: now))
        }
        try context.save()
    }

    /// Deletes a payment the user added, and the cloud copy with the next sync. A bank
    /// transaction is never deleted here. Returns whether one was.
    @discardableResult
    func deleteManualPayment(id: String) throws -> Bool {
        guard let item = stored(id: id), item.isManual else { return false }
        let removed = item.domain
        context.delete(item)
        try context.save()
        onDeleted?([removed])
        return true
    }

    // MARK: Retention

    /// How many transactions happened before `cutoff` (shown before the user shortens the period).
    func countOlder(than cutoff: Date) -> Int {
        (try? context.fetchCount(FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.timestamp < cutoff }))) ?? 0
    }

    /// Deletes transactions that happened before `cutoff`, and deletions of such transactions still
    /// waiting to reach the cloud. Returns their ids. Unlike other deletions this doesn't record
    /// tombstones (`onDeleted`): a tombstone keeps the row's encrypted content in the account, and
    /// expired rows are hard-deleted there instead (`CloudSyncService.queuePurge`).
    @discardableResult
    func deleteOlder(than cutoff: Date) throws -> Set<String> {
        var ids = Set<String>()
        for item in try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.timestamp < cutoff })) {
            ids.insert(item.id)
            context.delete(item)
        }
        for item in try context.fetch(FetchDescriptor<StoredPendingDeletion>()) where (item.transaction?.timestamp ?? cutoff) < cutoff {
            ids.insert(item.id)
            context.delete(item)
        }
        try context.save()
        return ids
    }

    // MARK: Local backup

    /// Every whole payment with its split, for Settings → Backup.
    func backupPayments() -> [LocalBackup.Payment] {
        allStored().sorted { $0.timestamp < $1.timestamp }.map { LocalBackup.Payment($0.domain, split: $0.split) }
    }

    /// Adds the backup's payments this device doesn't have, and gives the ones it has the user's
    /// edits from the backup where its copy has none (a category, a note, Count in spending, a split
    /// that still adds up). Bank refreshes and sync then treat them like any other payment.
    /// Returns how many were added and how many gained edits.
    @discardableResult
    func restore(newPayments: [LocalBackup.Payment], paymentsWithEdits: [LocalBackup.Payment],
                 now: Date = Date()) throws -> (added: Int, edited: Int) {
        var added = 0
        for payment in newPayments where !TransactionSplit.isPartID(payment.id) && stored(id: payment.id) == nil {
            let item = StoredTransaction(payment.transaction, updatedAt: now)
            if let split = payment.split, split.isValid(totalMinor: payment.amountMinor) { item.split = split }
            context.insert(item)
            added += 1
        }
        var edited = 0
        for payment in paymentsWithEdits {
            guard let item = stored(id: payment.id) else { continue }
            var changed = false
            if item.userCategoryRaw == nil, let raw = payment.userCategoryRaw, let category = SpendCategory(rawValue: raw) {
                item.userCategoryRaw = category.rawValue
                item.categoryRaw = category.rawValue
                changed = true
            }
            if (item.note ?? "").isEmpty, let note = payment.note, !note.isEmpty {
                item.note = note
                changed = true
            }
            if !item.isExcludedFromSpending, payment.isExcludedFromSpending {
                item.isExcludedFromSpending = true
                changed = true
            }
            if item.split == nil, let split = payment.split, TransactionSplit.canSplit(item.domain),
               split.isValid(totalMinor: item.amountMinor) {
                item.split = split
                changed = true
            }
            guard changed else { continue }
            item.updatedAt = now
            item.needsCloudPush = true
            edited += 1
        }
        try context.save()
        return (added, edited)
    }

    // MARK: Cloud sync

    func allStored() -> [StoredTransaction] {
        (try? context.fetch(FetchDescriptor<StoredTransaction>())) ?? []
    }

    /// Transactions changed since they were last pushed or pulled.
    func cloudDirty() -> [StoredTransaction] {
        (try? context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { $0.needsCloudPush == true }))) ?? []
    }

    func existingIDs(in ids: [String]) -> Set<String> {
        guard !ids.isEmpty else { return [] }
        let found = (try? context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        return Set(found.map(\.id))
    }

    /// The rows were pushed as they were at `date`. A row edited after that (during the upload)
    /// stays marked for the next push.
    func markCloudSynced(ids: Set<String>, at date: Date) {
        let list = Array(ids)
        let items = (try? context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { list.contains($0.id) }))) ?? []
        for item in items {
            item.cloudSyncedAt = date
            item.needsCloudPush = CloudMerge.isDirty(updatedAt: item.updatedAt, syncedAt: date)
        }
        try? context.save()
    }

    /// Applies pulled, decrypted rows (last write wins by server time; soft-deleted rows are
    /// removed). Returns true if anything changed.
    /// `pendingDeletionIDs`: rows deleted on this device whose deletion hasn't reached the server
    /// yet. A pulled (older) copy of one must not bring it back.
    @discardableResult
    func applyRemote(_ rows: [TransactionSyncRow], pendingDeletionIDs: Set<String> = [], now: Date = Date()) throws -> Bool {
        guard !rows.isEmpty else { return false }
        let ids = rows.map(\.id)
        let existing = try context.fetch(FetchDescriptor<StoredTransaction>(predicate: #Predicate { ids.contains($0.id) }))
        var byID = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = false
        for row in rows {
            let local = byID[row.id]
            let remoteUpdated = row.updatedAt.flatMap(ISO8601.date(from:))
            guard CloudMerge.shouldApplyRemote(remoteUpdatedAt: remoteUpdated, localUpdatedAt: local?.updatedAt,
                                               localSyncedAt: local?.cloudSyncedAt, localExists: local != nil) else { continue }
            if row.deletedAt != nil {
                if let local {
                    context.delete(local)
                    byID[row.id] = nil
                    changed = true
                }
                continue
            }
            if local == nil && pendingDeletionIDs.contains(row.id) { continue }
            // Still encrypted (sealed with a key this device lacks): nothing to apply.
            guard let transaction = row.bankTransaction else { continue }
            // A plaintext row from an older app version stays "not synced", so it is uploaded
            // again encrypted, which erases the plaintext copy on the server.
            let syncedAt: Date? = row.isLegacyPlaintext ? nil : now
            if let local {
                local.update(from: transaction, at: now)
                // The newer copy wins whole: no split there (or one from an older version) is no split.
                local.split = row.split
                local.cloudSyncedAt = syncedAt
                local.needsCloudPush = syncedAt == nil
            } else {
                let stored = StoredTransaction(transaction, updatedAt: now)
                stored.split = row.split
                stored.cloudSyncedAt = syncedAt
                stored.needsCloudPush = syncedAt == nil
                context.insert(stored)
                byID[row.id] = stored
            }
            changed = true
        }
        try context.save()
        return changed
    }

    /// Marks every transaction as not synced (another account signed in on this device).
    func resetCloudSyncState() {
        for item in allStored() {
            item.cloudSyncedAt = nil
            item.needsCloudPush = true
        }
        try? context.save()
    }

    // MARK: Pending deletions (not yet sent to the cloud)

    /// Records deletions; a transaction deleted again replaces its earlier entry.
    func addPendingDeletions(_ transactions: [BankTransaction], at date: Date = Date()) {
        guard !transactions.isEmpty else { return }
        let ids = transactions.map(\.id)
        let existing = (try? context.fetch(FetchDescriptor<StoredPendingDeletion>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
        for item in existing { context.delete(item) }
        for transaction in transactions {
            context.insert(StoredPendingDeletion(transaction: transaction, deletedAt: date))
        }
        try? context.save()
    }

    /// Oldest first.
    func pendingDeletions() -> [(transaction: BankTransaction, deletedAt: Date)] {
        let descriptor = FetchDescriptor<StoredPendingDeletion>(sortBy: [SortDescriptor(\.deletedAt)])
        return ((try? context.fetch(descriptor)) ?? []).compactMap { item in
            item.transaction.map { (transaction: $0, deletedAt: item.deletedAt) }
        }
    }

    func removePendingDeletions(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let list = Array(ids)
        for item in (try? context.fetch(FetchDescriptor<StoredPendingDeletion>(predicate: #Predicate { list.contains($0.id) }))) ?? [] {
            context.delete(item)
        }
        try? context.save()
    }
}
