import AccountKit
import Foundation
import SharedModels
import SwiftData

/// A savings goal kept on the device (SchemaV5). Changing stored properties needs a new schema
/// version (see SchemaVersions.swift).
@Model
final class StoredGoal {
    @Attribute(.unique) var id: String
    var name: String
    var targetMinor: Int
    var savedMinor: Int
    var targetDate: Date?
    /// Last local change.
    var updatedAt: Date
    /// When this goal was last known to match the cloud copy (pushed or pulled). Nil: never synced.
    var cloudSyncedAt: Date?
    /// True while this goal has local changes the cloud doesn't have yet.
    var needsCloudPush: Bool = true

    init(_ goal: SavingsGoal, updatedAt: Date = Date()) {
        id = goal.id
        name = goal.name
        targetMinor = goal.targetMinor
        savedMinor = goal.savedMinor
        targetDate = goal.targetDate
        self.updatedAt = updatedAt
    }

    /// Records a change that should reach the cloud.
    func update(from goal: SavingsGoal, at date: Date = Date()) {
        name = goal.name
        targetMinor = goal.targetMinor
        savedMinor = goal.savedMinor
        targetDate = goal.targetDate
        updatedAt = date
        needsCloudPush = true
    }

    var domain: SavingsGoal {
        SavingsGoal(id: id, name: name, targetMinor: targetMinor, savedMinor: savedMinor, targetDate: targetDate)
    }
}

// MARK: - Row mapping

extension GoalSyncRow {
    init(stored goal: SavingsGoal, userID: UUID, deletedAt: Date? = nil) {
        self.init(userID: userID, id: goal.id, content: GoalSyncContent(
            name: goal.name, targetMinor: goal.targetMinor, savedMinor: goal.savedMinor, targetDate: goal.targetDate
        ), deletedAt: deletedAt)
    }

    /// Nil while the row is still encrypted.
    var savingsGoal: SavingsGoal? {
        guard let content else { return nil }
        return SavingsGoal(id: id, name: content.name, targetMinor: content.targetMinor, savedMinor: content.savedMinor,
                           targetDate: content.targetDate)
    }
}
