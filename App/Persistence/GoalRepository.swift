import AccountKit
import Foundation
import SharedModels
import SwiftData

/// Reads and writes savings goals. Runs on the main actor with the main context, like the other
/// repositories: a handful of goals is small enough for that.
@MainActor
final class GoalRepository {
    // Keep the container alive: a ModelContext does not retain it.
    private let container: ModelContainer
    private let context: ModelContext

    /// Called with the ids of goals the user deleted, so cloud sync can delete them from the
    /// account too.
    var onDeleted: (@MainActor ([String]) -> Void)?

    init(container: ModelContainer) {
        self.container = container
        context = container.mainContext
    }

    /// Every goal, by name.
    func goals() -> [SavingsGoal] {
        allStored().map(\.domain).sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func goal(id: String) -> SavingsGoal? {
        stored(ids: [id]).first?.domain
    }

    /// Adds the goal, or records a change to it. Either way it is uploaded at the next sync.
    func save(_ goal: SavingsGoal, now: Date = Date()) throws {
        if let existing = stored(ids: [goal.id]).first {
            guard existing.domain != goal else { return }
            existing.update(from: goal, at: now)
        } else {
            context.insert(StoredGoal(goal, updatedAt: now))
        }
        try context.save()
    }

    /// Adds the goals from a backup that this device doesn't have (by id). Returns how many.
    @discardableResult
    func restore(_ goals: [SavingsGoal], now: Date = Date()) throws -> Int {
        let existing = Set(stored(ids: goals.map(\.id)).map(\.id))
        let new = goals.filter { !existing.contains($0.id) }
        for goal in new { context.insert(StoredGoal(goal, updatedAt: now)) }
        try context.save()
        return new.count
    }

    /// Deletes the goal here and tells cloud sync, which removes it from the account and from the
    /// user's other devices.
    func delete(id: String) throws {
        let found = stored(ids: [id])
        guard !found.isEmpty else { return }
        for goal in found {
            context.delete(goal)
        }
        try context.save()
        onDeleted?([id])
    }

    /// Removes every goal from this device only (erasing local data): nothing is deleted from the
    /// account.
    func deleteAll() throws {
        try context.delete(model: StoredGoal.self)
        try context.save()
    }

    // MARK: Cloud sync

    private func allStored() -> [StoredGoal] {
        (try? context.fetch(FetchDescriptor<StoredGoal>())) ?? []
    }

    private func stored(ids: [String]) -> [StoredGoal] {
        guard !ids.isEmpty else { return [] }
        return (try? context.fetch(FetchDescriptor<StoredGoal>(predicate: #Predicate { ids.contains($0.id) }))) ?? []
    }

    /// Goals changed since they were last pushed or pulled.
    func cloudDirty() -> [SavingsGoal] {
        ((try? context.fetch(FetchDescriptor<StoredGoal>(predicate: #Predicate { $0.needsCloudPush == true }))) ?? []).map(\.domain)
    }

    func existingIDs(in ids: [String]) -> Set<String> {
        Set(stored(ids: ids).map(\.id))
    }

    /// The goals were pushed as they were at `date`; one edited during the upload stays marked.
    func markCloudSynced(ids: Set<String>, at date: Date) {
        for goal in stored(ids: Array(ids)) {
            goal.cloudSyncedAt = date
            goal.needsCloudPush = CloudMerge.isDirty(updatedAt: goal.updatedAt, syncedAt: date)
        }
        try? context.save()
    }

    /// Applies pulled, decrypted rows (last write wins by server time; soft-deleted rows are
    /// removed). Returns true if anything changed.
    /// `pendingDeletionIDs`: goals deleted on this device whose deletion hasn't reached the server
    /// yet. A pulled (older) copy of one must not bring it back.
    @discardableResult
    func applyRemote(_ rows: [GoalSyncRow], pendingDeletionIDs: Set<String> = [], now: Date = Date()) throws -> Bool {
        guard !rows.isEmpty else { return false }
        var byID = Dictionary(stored(ids: rows.map(\.id)).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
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
            guard let goal = row.savingsGoal else { continue }
            if let local {
                local.update(from: goal, at: now)
                local.cloudSyncedAt = now
                local.needsCloudPush = false
            } else {
                let stored = StoredGoal(goal, updatedAt: now)
                stored.cloudSyncedAt = now
                stored.needsCloudPush = false
                context.insert(stored)
                byID[row.id] = stored
            }
            changed = true
        }
        try context.save()
        return changed
    }

    /// Marks every goal as not synced (another account signed in on this device, or the account's
    /// encryption key changed).
    func resetCloudSyncState() {
        for goal in allStored() {
            goal.cloudSyncedAt = nil
            goal.needsCloudPush = true
        }
        try? context.save()
    }
}
