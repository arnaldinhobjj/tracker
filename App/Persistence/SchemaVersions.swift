import Foundation
import SwiftData

// Every shipped shape of the store, so SwiftData can migrate any existing database step by step.
//
// Rules for changing the store:
// 1. Never edit a frozen version (SchemaV1, ...): it must match what is on users' devices.
// 2. Add a new version with the current models, and a stage in `DayLedgerMigrationPlan`.
// 3. Add a test to PersistenceMigrationTests that opens a store written by the previous version.

/// The store as shipped up to and including Sprint 1 (frozen copy of the models).
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [StoredTransaction.self, StoredVisit.self] }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }
}

/// Sprint 2: `needsCloudPush` on transactions and visits (found with a predicate instead of
/// loading every row on each sync) and `StoredPendingDeletion` (replaces the list in UserDefaults).
/// Frozen copy of the models as shipped up to and including Sprint 6.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }
    static var models: [any PersistentModel.Type] { [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self] }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?, needsCloudPush: Bool) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
            self.needsCloudPush = needsCloudPush
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredPendingDeletion {
        @Attribute(.unique) var id: String
        var transactionData: Data
        var deletedAt: Date

        init(id: String, transactionData: Data, deletedAt: Date) {
            self.id = id
            self.transactionData = transactionData
            self.deletedAt = deletedAt
        }
    }
}

/// Feature release: `userCategoryRaw` on transactions (a category the user chose, kept when the
/// bank sends the transaction again). Frozen copy of the models.
enum SchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(3, 0, 0) }
    static var models: [any PersistentModel.Type] { [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self] }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true
        var userCategoryRaw: String?

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?, needsCloudPush: Bool) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
            self.needsCloudPush = needsCloudPush
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredPendingDeletion {
        @Attribute(.unique) var id: String
        var transactionData: Data
        var deletedAt: Date

        init(id: String, transactionData: Data, deletedAt: Date) {
            self.id = id
            self.transactionData = transactionData
            self.deletedAt = deletedAt
        }
    }
}

/// Feature release: `note` and `isExcludedFromSpending` on transactions. Frozen copy of the models.
enum SchemaV4: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(4, 0, 0) }
    static var models: [any PersistentModel.Type] { [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self] }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true
        var userCategoryRaw: String?
        var note: String?
        var isExcludedFromSpending: Bool = false

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?, needsCloudPush: Bool) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
            self.needsCloudPush = needsCloudPush
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredPendingDeletion {
        @Attribute(.unique) var id: String
        var transactionData: Data
        var deletedAt: Date

        init(id: String, transactionData: Data, deletedAt: Date) {
            self.id = id
            self.transactionData = transactionData
            self.deletedAt = deletedAt
        }
    }
}

/// Savings goals: the new `StoredGoal` entity; transactions, visits and pending deletions are
/// unchanged. Frozen copy of the models.
enum SchemaV5: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(5, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self, StoredGoal.self]
    }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true
        var userCategoryRaw: String?
        var note: String?
        var isExcludedFromSpending: Bool = false

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?, needsCloudPush: Bool) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
            self.needsCloudPush = needsCloudPush
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredPendingDeletion {
        @Attribute(.unique) var id: String
        var transactionData: Data
        var deletedAt: Date

        init(id: String, transactionData: Data, deletedAt: Date) {
            self.id = id
            self.transactionData = transactionData
            self.deletedAt = deletedAt
        }
    }

    @Model
    final class StoredGoal {
        @Attribute(.unique) var id: String
        var name: String
        var targetMinor: Int
        var savedMinor: Int
        var targetDate: Date?
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, name: String, targetMinor: Int, savedMinor: Int, targetDate: Date?, updatedAt: Date) {
            self.id = id
            self.name = name
            self.targetMinor = targetMinor
            self.savedMinor = savedMinor
            self.targetDate = targetDate
            self.updatedAt = updatedAt
        }
    }
}

/// Manual payments: `isManual` on transactions (a payment the user added, which bank refreshes
/// never replace or remove). Frozen copy of the models as shipped up to and including Plan 2 Wave 1.
enum SchemaV6: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(6, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self, StoredGoal.self]
    }

    @Model
    final class StoredTransaction {
        @Attribute(.unique) var id: String
        var accountID: String
        var merchant: String
        var rawDescription: String
        var amountMinor: Int
        var currency: String
        var directionRaw: String
        var bankCategory: String
        var categoryRaw: String
        var timestamp: Date
        var hasTime: Bool
        var isPending: Bool
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true
        var userCategoryRaw: String?
        var note: String?
        var isExcludedFromSpending: Bool = false
        var isManual: Bool = false

        init(id: String, accountID: String, merchant: String, rawDescription: String, amountMinor: Int, currency: String,
             directionRaw: String, bankCategory: String, categoryRaw: String, timestamp: Date, hasTime: Bool, isPending: Bool,
             updatedAt: Date, cloudSyncedAt: Date?, needsCloudPush: Bool) {
            self.id = id
            self.accountID = accountID
            self.merchant = merchant
            self.rawDescription = rawDescription
            self.amountMinor = amountMinor
            self.currency = currency
            self.directionRaw = directionRaw
            self.bankCategory = bankCategory
            self.categoryRaw = categoryRaw
            self.timestamp = timestamp
            self.hasTime = hasTime
            self.isPending = isPending
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
            self.needsCloudPush = needsCloudPush
        }
    }

    @Model
    final class StoredVisit {
        @Attribute(.unique) var id: String
        var arrival: Date
        var departure: Date?
        var latitude: Double
        var longitude: Double
        var placeName: String?
        var placeCategory: String?
        var isNamedPlace: Bool
        var isResolved: Bool
        var calendarEventID: String?
        var calendarContentHash: String?
        var calendarSyncedAt: Date?
        var updatedAt: Date?
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, arrival: Date, departure: Date?, latitude: Double, longitude: Double, isNamedPlace: Bool, isResolved: Bool,
             updatedAt: Date?, cloudSyncedAt: Date?) {
            self.id = id
            self.arrival = arrival
            self.departure = departure
            self.latitude = latitude
            self.longitude = longitude
            self.isNamedPlace = isNamedPlace
            self.isResolved = isResolved
            self.updatedAt = updatedAt
            self.cloudSyncedAt = cloudSyncedAt
        }
    }

    @Model
    final class StoredPendingDeletion {
        @Attribute(.unique) var id: String
        var transactionData: Data
        var deletedAt: Date

        init(id: String, transactionData: Data, deletedAt: Date) {
            self.id = id
            self.transactionData = transactionData
            self.deletedAt = deletedAt
        }
    }

    @Model
    final class StoredGoal {
        @Attribute(.unique) var id: String
        var name: String
        var targetMinor: Int
        var savedMinor: Int
        var targetDate: Date?
        var updatedAt: Date
        var cloudSyncedAt: Date?
        var needsCloudPush: Bool = true

        init(id: String, name: String, targetMinor: Int, savedMinor: Int, targetDate: Date?, updatedAt: Date) {
            self.id = id
            self.name = name
            self.targetMinor = targetMinor
            self.savedMinor = savedMinor
            self.targetDate = targetDate
            self.updatedAt = updatedAt
        }
    }
}

/// Split payments: `splitData` on transactions (the parts a payment was divided into, encoded
/// `TransactionSplit`). The current models are the top-level types.
enum SchemaV7: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(7, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [StoredTransaction.self, StoredVisit.self, StoredPendingDeletion.self, StoredGoal.self]
    }
}

enum DayLedgerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self, SchemaV3.self, SchemaV4.self, SchemaV5.self, SchemaV6.self, SchemaV7.self] }
    static var stages: [MigrationStage] { [v1ToV2, v2ToV3, v3ToV4, v4ToV5, v5ToV6, v6ToV7] }

    /// A new optional column: nothing to fill in (every existing category is automatic).
    static var v2ToV3: MigrationStage { .lightweight(fromVersion: SchemaV2.self, toVersion: SchemaV3.self) }

    /// An optional note and a flag with a default: nothing to fill in.
    static var v3ToV4: MigrationStage { .lightweight(fromVersion: SchemaV3.self, toVersion: SchemaV4.self) }

    /// A new, empty entity for savings goals: nothing to fill in.
    static var v4ToV5: MigrationStage { .lightweight(fromVersion: SchemaV4.self, toVersion: SchemaV5.self) }

    /// A flag with a default: every existing transaction came from a bank.
    static var v5ToV6: MigrationStage { .lightweight(fromVersion: SchemaV5.self, toVersion: SchemaV6.self) }

    /// A new optional column: nothing was split before.
    static var v6ToV7: MigrationStage { .lightweight(fromVersion: SchemaV6.self, toVersion: SchemaV7.self) }

    /// Adds the new columns and entity (lightweight), then sets `needsCloudPush` from what V1 knew:
    /// a row needs uploading when it changed after it last matched the cloud, or never did.
    static var v1ToV2: MigrationStage { .custom(
        fromVersion: SchemaV1.self,
        toVersion: SchemaV2.self,
        willMigrate: nil,
        didMigrate: { context in
            for transaction in try context.fetch(FetchDescriptor<SchemaV2.StoredTransaction>()) {
                transaction.needsCloudPush = CloudMerge.isDirty(updatedAt: transaction.updatedAt, syncedAt: transaction.cloudSyncedAt)
            }
            for visit in try context.fetch(FetchDescriptor<SchemaV2.StoredVisit>()) {
                visit.needsCloudPush = CloudMerge.isDirty(updatedAt: visit.updatedAt, syncedAt: visit.cloudSyncedAt)
            }
            try context.save()
        }
    ) }
}
