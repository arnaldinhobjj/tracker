import Foundation

/// Deletes transactions and visits older than the user's retention period (Settings → Keep
/// history) from this device, and hands their ids to cloud sync, which deletes them from the
/// account too. Runs in the sync pipeline (after the bank and after pulling from the account) and
/// when the user shortens the period. With "Forever" (the default) it does nothing.
@MainActor
final class RetentionService {
    private let settings: AppSettings
    private let transactions: TransactionRepository
    private let visits: VisitRepository

    /// Ids deleted here, for the cloud copy (`CloudSyncService.queuePurge`).
    var onPruned: (@MainActor (_ transactionIDs: Set<String>, _ visitIDs: Set<String>) -> Void)?
    /// Something was deleted: refresh what's on screen.
    var onDataChanged: (@MainActor () -> Void)?
    /// True while cloud sync applies retention for a signed-in account. The period is account-wide
    /// and may have been changed on another device since this one last synced, so pruning then
    /// waits until cloud sync has fetched the account's settings (it calls `apply` itself).
    var isManagedByCloudSync: @MainActor () -> Bool = { false }

    init(settings: AppSettings, transactions: TransactionRepository, visits: VisitRepository) {
        self.settings = settings
        self.transactions = transactions
        self.visits = visits
    }

    /// What `apply` would delete with `retention` (shown before the user confirms a shorter period).
    func count(for retention: DataRetention, now: Date = Date()) -> (transactions: Int, visits: Int) {
        guard let cutoff = retention.cutoff(now: now) else { return (0, 0) }
        return (transactions.countOlder(than: cutoff), visits.countOlder(than: cutoff))
    }

    /// The pipeline's own retention step: prunes only when no account sync will do it after
    /// reconciling settings (a stale, shorter period must never delete history the user now keeps).
    @discardableResult
    func applyUnlessManagedByCloudSync(now: Date = Date()) -> Bool {
        guard !isManagedByCloudSync() else { return false }
        return apply(now: now)
    }

    /// Returns true if anything was deleted.
    @discardableResult
    func apply(now: Date = Date()) -> Bool {
        guard let cutoff = settings.dataRetention.cutoff(now: now) else { return false }
        do {
            let transactionIDs = try transactions.deleteOlder(than: cutoff)
            let visitIDs = try visits.deleteOlder(than: cutoff)
            guard !transactionIDs.isEmpty || !visitIDs.isEmpty else { return false }
            Log.persistence.info("Retention removed \(transactionIDs.count) transactions and \(visitIDs.count) visits")
            onPruned?(transactionIDs, visitIDs)
            onDataChanged?()
            return true
        } catch {
            Log.persistence.error("Retention failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }
}
