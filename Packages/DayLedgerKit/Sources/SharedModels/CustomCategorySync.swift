import Foundation

/// Cloud sync's notes about the user's own categories on this device: when each was last changed
/// here and last matched the account, and which were deleted here but not yet in the account.
///
/// Kept next to the list in the app's defaults (`storageKey`). `CustomCategories.replace(with:)`
/// records every local change; cloud sync reads the notes to know what to send, and applies what
/// it pulls with `applying(_:to:now:)`. The rules are those of the other synced data
/// (docs/backend-contract.md, "Sync"): a category nobody changed here takes the account's version,
/// and when both changed the later change wins.
public struct CustomCategorySyncState: Codable, Equatable, Sendable {
    public static let storageKey = "categories.custom.sync"

    public struct Entry: Codable, Equatable, Sendable {
        /// When the category was last added or changed on this device.
        public var updatedAt: Date
        /// When it last matched the account; nil when it never has.
        public var syncedAt: Date?

        public init(updatedAt: Date, syncedAt: Date? = nil) {
            self.updatedAt = updatedAt
            self.syncedAt = syncedAt
        }
    }

    /// By category id. A category without an entry (made before categories synced) counts as
    /// changed, so it is sent once.
    public var entries: [String: Entry]
    /// Categories deleted here whose deletion hasn't reached the account yet: id to deletion time.
    public var deletions: [String: Date]

    public init(entries: [String: Entry] = [:], deletions: [String: Date] = [:]) {
        self.entries = entries
        self.deletions = deletions
    }

    // MARK: Storage

    public static func read(from defaults: UserDefaults) -> CustomCategorySyncState {
        guard let data = defaults.data(forKey: storageKey),
              let state = try? JSONDecoder().decode(CustomCategorySyncState.self, from: data) else { return CustomCategorySyncState() }
        return state
    }

    public func write(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.storageKey)
    }

    // MARK: Local changes

    /// The notes after the user changed the list from `old` to `new` at `date`.
    public func recording(from old: [CustomCategory], to new: [CustomCategory], at date: Date) -> CustomCategorySyncState {
        var state = self
        let before = Dictionary(old.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = Set(new.map(\.id))
        for category in new where before[category.id] != category {
            state.entries[category.id, default: Entry(updatedAt: date)].updatedAt = date
            state.deletions[category.id] = nil
        }
        for category in old where !kept.contains(category.id) {
            state.entries[category.id] = nil
            state.deletions[category.id] = date
        }
        return state
    }

    /// Whether the category changed here since it last matched the account.
    public func isDirty(_ id: String) -> Bool {
        guard let entry = entries[id], let syncedAt = entry.syncedAt else { return true }
        return entry.updatedAt > syncedAt
    }

    /// The categories to send to the account.
    public func dirty(in categories: [CustomCategory]) -> [CustomCategory] {
        categories.filter { isDirty($0.id) }
    }

    /// The categories were sent as they were at `date`; one changed during the upload stays dirty.
    public mutating func markSynced(_ ids: Set<String>, at date: Date) {
        for id in ids {
            if entries[id] != nil {
                entries[id]?.syncedAt = date
            } else {
                entries[id] = Entry(updatedAt: date, syncedAt: date)
            }
        }
    }

    /// Deletions sent: drops the ones in `sent` that weren't made again meanwhile.
    public mutating func clearDeletions(_ sent: [String: Date]) {
        for (id, date) in sent where deletions[id] == date {
            deletions[id] = nil
        }
    }

    /// Everything here must be sent again (another account, or the account's key changed).
    public mutating func resetSync() {
        entries = entries.mapValues { Entry(updatedAt: $0.updatedAt, syncedAt: nil) }
    }

    // MARK: Changes from the account

    /// A category as pulled from the account.
    public struct Remote: Equatable, Sendable {
        public var id: String
        /// Nil for a deletion.
        public var category: CustomCategory?
        /// The server's time for the row.
        public var updatedAt: Date?

        public init(id: String, category: CustomCategory?, updatedAt: Date?) {
            self.id = id
            self.category = category
            self.updatedAt = updatedAt
        }
    }

    public struct Applied: Equatable, Sendable {
        public var categories: [CustomCategory]
        public var state: CustomCategorySyncState
        public var changed: Bool
    }

    /// Applies pulled categories to the list: new ones go at the end, changed ones keep their
    /// place, deleted ones leave it (their payments then read as Other, as on the device that
    /// deleted them). A category deleted here and not yet in the account isn't brought back.
    public func applying(_ remote: [Remote], to categories: [CustomCategory], now: Date) -> Applied {
        var list = categories
        var state = self
        var changed = false
        for row in remote {
            guard CustomCategories.isCustomRawValue(row.id) else { continue }
            let index = list.firstIndex { $0.id == row.id }
            guard Self.shouldApplyRemote(remoteUpdatedAt: row.updatedAt, local: index == nil ? nil : state.entries[row.id],
                                         localExists: index != nil, isDirty: state.isDirty(row.id)) else { continue }
            guard var category = row.category else {
                if let index {
                    list.remove(at: index)
                    changed = true
                }
                state.entries[row.id] = nil
                continue
            }
            if index == nil && state.deletions[row.id] != nil { continue }
            category.id = row.id
            category.name = CustomCategories.cleanName(category.name)
            guard !category.name.isEmpty else { continue }
            if let index {
                if list[index] != category {
                    list[index] = category
                    changed = true
                }
            } else {
                list.append(category)
                changed = true
            }
            state.entries[row.id] = Entry(updatedAt: now, syncedAt: now)
        }
        return Applied(categories: list, state: state, changed: changed)
    }

    /// Untouched local categories always take the account's version; when both changed, the later
    /// change wins (ties go to the account). Same rule as `CloudMerge` in the app.
    static func shouldApplyRemote(remoteUpdatedAt: Date?, local: Entry?, localExists: Bool, isDirty: Bool) -> Bool {
        guard localExists, isDirty else { return true }
        guard let remoteUpdatedAt else { return false }
        guard let localUpdatedAt = local?.updatedAt else { return true }
        return remoteUpdatedAt >= localUpdatedAt
    }
}
