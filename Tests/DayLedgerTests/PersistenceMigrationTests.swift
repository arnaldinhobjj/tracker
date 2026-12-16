import BankKit
import LocationKit
import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

/// The store on users' devices must open (and migrate) with every new version, and an unreadable
/// store must never brick the app or silently lose the old file.
@MainActor
final class PersistenceMigrationTests: XCTestCase {
    private func makeStoreURL() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("dayledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("DayLedger.store")
    }

    private func v1Transaction(_ id: String, updatedAt: TimeInterval, syncedAt: TimeInterval?) -> SchemaV1.StoredTransaction {
        SchemaV1.StoredTransaction(id: id, accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 1_287, currency: "GBP",
                                   directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "groceries", timestamp: Date(),
                                   hasTime: true, isPending: false, updatedAt: Date(timeIntervalSince1970: updatedAt),
                                   cloudSyncedAt: syncedAt.map(Date.init(timeIntervalSince1970:)))
    }

    func testAStoreWrittenByVersion1MigratesKeepingDataAndUploadState() throws {
        let url = try makeStoreURL()
        do {
            let v1 = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(for: v1, configurations: ModelConfiguration(schema: v1, url: url))
            let context = ModelContext(container)
            context.insert(v1Transaction("clean", updatedAt: 1_000, syncedAt: 2_000))
            context.insert(v1Transaction("edited", updatedAt: 3_000, syncedAt: 2_000))
            context.insert(v1Transaction("never", updatedAt: 1_000, syncedAt: nil))
            context.insert(SchemaV1.StoredVisit(id: "v-clean", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: true, isResolved: true, updatedAt: Date(timeIntervalSince1970: 1_000),
                                                cloudSyncedAt: Date(timeIntervalSince1970: 2_000)))
            context.insert(SchemaV1.StoredVisit(id: "v-new", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: false, isResolved: false, updatedAt: Date(), cloudSyncedAt: nil))
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        XCTAssertEqual(transactions.allStored().count, 3, "No data lost")
        XCTAssertEqual(Set(transactions.cloudDirty().map(\.id)), ["edited", "never"], "Upload state carried over")
        let visits = VisitRepository(container: container)
        XCTAssertEqual(visits.allVisits().count, 2)
        XCTAssertEqual(visits.cloudDirty().map(\.id), ["v-new"])
        XCTAssertTrue(transactions.pendingDeletions().isEmpty, "The new entity exists and is empty")
    }

    func testAStoreWrittenByVersion2MigratesWithAutomaticCategories() throws {
        let url = try makeStoreURL()
        do {
            let v2 = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(for: v2, configurations: ModelConfiguration(schema: v2, url: url))
            let context = ModelContext(container)
            context.insert(SchemaV2.StoredTransaction(
                id: "t1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 1_287, currency: "GBP",
                directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "groceries", timestamp: Date(), hasTime: true,
                isPending: false, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: Date(timeIntervalSince1970: 2_000),
                needsCloudPush: false))
            context.insert(SchemaV2.StoredVisit(id: "v1", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: true, isResolved: true, updatedAt: nil, cloudSyncedAt: nil))
            let deleted = BankTransaction(id: "t0", accountID: "a", merchant: "Pret", rawDescription: "PRET", amountMinor: 500,
                                          direction: .debit, bankCategory: "PURCHASE", category: .coffee, timestamp: Date(),
                                          hasTime: true, isPending: true)
            context.insert(SchemaV2.StoredPendingDeletion(id: "t0", transactionData: try JSONEncoder().encode(deleted), deletedAt: Date()))
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        let migrated = try XCTUnwrap(transactions.transaction(id: "t1"))
        XCTAssertEqual(migrated.category, .groceries)
        XCTAssertNil(migrated.userCategory, "Every existing category is automatic")
        XCTAssertTrue(transactions.cloudDirty().isEmpty, "Upload state carried over")
        XCTAssertEqual(transactions.pendingDeletions().map(\.transaction.id), ["t0"], "Deletions waiting for the cloud are kept")
        XCTAssertEqual(VisitRepository(container: container).allVisits().count, 1)
    }

    func testAStoreWrittenByVersion3KeepsChosenCategoriesAndHasNoNotes() throws {
        let url = try makeStoreURL()
        do {
            let v3 = Schema(versionedSchema: SchemaV3.self)
            let container = try ModelContainer(for: v3, configurations: ModelConfiguration(schema: v3, url: url))
            let context = ModelContext(container)
            let transaction = SchemaV3.StoredTransaction(
                id: "t1", accountID: "a", merchant: "Amazon", rawDescription: "AMAZON", amountMinor: 2_000, currency: "GBP",
                directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "groceries", timestamp: Date(), hasTime: true,
                isPending: false, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: Date(timeIntervalSince1970: 2_000),
                needsCloudPush: false)
            transaction.userCategoryRaw = "groceries"
            context.insert(transaction)
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        let migrated = try XCTUnwrap(transactions.transaction(id: "t1"))
        XCTAssertEqual(migrated.userCategory, .groceries, "The chosen category is kept")
        XCTAssertNil(migrated.note)
        XCTAssertFalse(migrated.isExcludedFromSpending, "Everything still counts")
        XCTAssertTrue(transactions.cloudDirty().isEmpty, "Nothing to re-upload")
    }

    func testAStoreWrittenByVersion4KeepsEverythingAndGainsEmptySavingsGoals() throws {
        let url = try makeStoreURL()
        do {
            let v4 = Schema(versionedSchema: SchemaV4.self)
            let container = try ModelContainer(for: v4, configurations: ModelConfiguration(schema: v4, url: url))
            let context = ModelContext(container)
            let transaction = SchemaV4.StoredTransaction(
                id: "t1", accountID: "a", merchant: "Amazon", rawDescription: "AMAZON", amountMinor: 2_000, currency: "GBP",
                directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "shopping", timestamp: Date(), hasTime: true,
                isPending: false, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: Date(timeIntervalSince1970: 2_000),
                needsCloudPush: false)
            transaction.userCategoryRaw = "shopping"
            transaction.note = "Birthday present"
            transaction.isExcludedFromSpending = true
            context.insert(transaction)
            context.insert(SchemaV4.StoredVisit(id: "v1", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: true, isResolved: true, updatedAt: nil, cloudSyncedAt: nil))
            let deleted = BankTransaction(id: "t0", accountID: "a", merchant: "Pret", rawDescription: "PRET", amountMinor: 500,
                                          direction: .debit, bankCategory: "PURCHASE", category: .coffee, timestamp: Date(),
                                          hasTime: true, isPending: true)
            context.insert(SchemaV4.StoredPendingDeletion(id: "t0", transactionData: try JSONEncoder().encode(deleted), deletedAt: Date()))
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        let migrated = try XCTUnwrap(transactions.transaction(id: "t1"))
        XCTAssertEqual(migrated.userCategory, .shopping)
        XCTAssertEqual(migrated.note, "Birthday present")
        XCTAssertTrue(migrated.isExcludedFromSpending)
        XCTAssertTrue(transactions.cloudDirty().isEmpty, "Nothing to re-upload")
        XCTAssertEqual(transactions.pendingDeletions().map(\.transaction.id), ["t0"])
        XCTAssertEqual(VisitRepository(container: container).allVisits().count, 1)

        let context = ModelContext(container)
        XCTAssertTrue(try context.fetch(FetchDescriptor<StoredGoal>()).isEmpty, "The new entity exists and is empty")
        context.insert(StoredGoal(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)))
        try context.save()
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<StoredGoal>()).map(\.name), ["Holiday"], "And can be written to")
    }

    func testAStoreWrittenByVersion5KeepsEverythingAndEveryTransactionIsFromABank() throws {
        let url = try makeStoreURL()
        do {
            let v5 = Schema(versionedSchema: SchemaV5.self)
            let container = try ModelContainer(for: v5, configurations: ModelConfiguration(schema: v5, url: url))
            let context = ModelContext(container)
            let transaction = SchemaV5.StoredTransaction(
                id: "a:1", accountID: "a", merchant: "Pret", rawDescription: "PRET", amountMinor: 450, currency: "GBP",
                directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "coffee", timestamp: Date(), hasTime: true,
                isPending: true, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: Date(timeIntervalSince1970: 2_000),
                needsCloudPush: false)
            transaction.note = "Flat white"
            context.insert(transaction)
            context.insert(SchemaV5.StoredGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000, targetDate: nil,
                                               updatedAt: Date(timeIntervalSince1970: 1_000)))
            context.insert(SchemaV5.StoredVisit(id: "v1", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: true, isResolved: true, updatedAt: nil, cloudSyncedAt: nil))
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        let stored = try XCTUnwrap(transactions.allStored().first)
        XCTAssertFalse(stored.isManual, "Everything written before manual payments came from a bank")
        XCTAssertEqual(stored.domain.note, "Flat white")
        XCTAssertTrue(transactions.cloudDirty().isEmpty, "Nothing to re-upload")
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<StoredGoal>()).map(\.name), ["Holiday"])
        XCTAssertEqual(VisitRepository(container: container).allVisits().count, 1)

        // A bank refresh still replaces the old pending payment, and a payment added by hand can be saved.
        try transactions.apply([], refreshedAccountIDs: ["a"])
        XCTAssertNil(transactions.transaction(id: "a:1"))
        let cash = BankTransaction(id: "manual:1", accountID: ManualPayment.accountID, merchant: "Market", rawDescription: "Market",
                                   amountMinor: 300, direction: .debit, bankCategory: ManualPayment.bankCategory, category: .groceries,
                                   timestamp: Date(), hasTime: true, isPending: false)
        try transactions.saveManualPayment(cash)
        XCTAssertEqual(transactions.allStored().filter(\.isManual).map(\.id), ["manual:1"])
    }

    func testAStoreWrittenByVersion6KeepsEverythingAndNothingIsSplit() throws {
        let url = try makeStoreURL()
        do {
            let v6 = Schema(versionedSchema: SchemaV6.self)
            let container = try ModelContainer(for: v6, configurations: ModelConfiguration(schema: v6, url: url))
            let context = ModelContext(container)
            let transaction = SchemaV6.StoredTransaction(
                id: "a:1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 3_000, currency: "GBP",
                directionRaw: "debit", bankCategory: "PURCHASE", categoryRaw: "groceries", timestamp: Date(), hasTime: true,
                isPending: false, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: Date(timeIntervalSince1970: 2_000),
                needsCloudPush: false)
            transaction.note = "Weekly shop"
            context.insert(transaction)
            let cash = SchemaV6.StoredTransaction(
                id: "manual:1", accountID: "manual", merchant: "Market", rawDescription: "Market", amountMinor: 300, currency: "GBP",
                directionRaw: "debit", bankCategory: "MANUAL", categoryRaw: "groceries", timestamp: Date(), hasTime: true,
                isPending: false, updatedAt: Date(timeIntervalSince1970: 1_000), cloudSyncedAt: nil, needsCloudPush: true)
            cash.isManual = true
            context.insert(cash)
            context.insert(SchemaV6.StoredGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000, targetDate: nil,
                                               updatedAt: Date(timeIntervalSince1970: 1_000)))
            context.insert(SchemaV6.StoredVisit(id: "v1", arrival: Date(), departure: nil, latitude: 51.5, longitude: -0.1,
                                                isNamedPlace: true, isResolved: true, updatedAt: nil, cloudSyncedAt: nil))
            try context.save()
        }

        let (container, result) = PersistenceController.open(at: url)

        XCTAssertEqual(result, .opened)
        let transactions = TransactionRepository(container: container)
        let stored = try XCTUnwrap(transactions.allStored().first { $0.id == "a:1" })
        XCTAssertNil(stored.splitData, "Nothing was split before")
        XCTAssertEqual(stored.domain.note, "Weekly shop")
        XCTAssertEqual(transactions.allStored().filter(\.isManual).map(\.id), ["manual:1"])
        XCTAssertEqual(transactions.cloudDirty().map(\.id), ["manual:1"], "Upload state is kept")
        XCTAssertEqual(try ModelContext(container).fetch(FetchDescriptor<StoredGoal>()).map(\.name), ["Holiday"])
        XCTAssertEqual(VisitRepository(container: container).allVisits().count, 1)

        // The migrated payment can be split.
        let split = TransactionSplit(parts: [.init(amountMinor: 2_000, category: .groceries), .init(amountMinor: 1_000, category: .home)])
        XCTAssertTrue(try transactions.setSplit(split, forTransactionID: "a:1"))
        XCTAssertEqual(transactions.split(forTransactionID: "a:1"), split)
    }

    func testAnUnreadableStoreIsMovedAsideAndReplaced() throws {
        let url = try makeStoreURL()
        let garbage = Data("not a database".utf8)
        try garbage.write(to: url)

        let (container, result) = PersistenceController.open(at: url)

        guard case .recreated(let movedTo) = result else { return XCTFail("Expected a new store, got \(result)") }
        XCTAssertEqual(try Data(contentsOf: movedTo), garbage, "The old file is kept, not deleted")
        let repository = TransactionRepository(container: container)
        try repository.apply(MockBankService.sampleTransactions(for: Date()), refreshedAccountIDs: [])
        XCTAssertFalse(repository.allStored().isEmpty, "The new store works")
    }

    func testRecreatingTheStoreResetsSyncBookkeepingOnly() {
        let defaults = UserDefaults(suiteName: "persistence.\(UUID().uuidString)")!
        defaults.set(Data(), forKey: "cloud.cursor.user.transactions")
        defaults.set("abc", forKey: "cloud.keyID.user")
        defaults.set(Date(), forKey: "bank.lastSuccessfulSync")
        defaults.set(true, forKey: "settings.locationLogging")

        PersistenceController.resetSyncBookkeeping(defaults)

        XCTAssertNil(defaults.object(forKey: "cloud.cursor.user.transactions"))
        XCTAssertNil(defaults.object(forKey: "cloud.keyID.user"))
        XCTAssertNil(defaults.object(forKey: "bank.lastSuccessfulSync"))
        XCTAssertEqual(defaults.object(forKey: "settings.locationLogging") as? Bool, true, "Preferences are kept")
    }
}

/// The upload flag replaces comparing dates on every row of every sync.
@MainActor
final class CloudDirtyFlagTests: XCTestCase {
    private func transaction(_ id: String) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Costa", rawDescription: "COSTA", amountMinor: 340, direction: .debit,
                        bankCategory: "PURCHASE", category: .coffee, timestamp: Date(), hasTime: true, isPending: false)
    }

    func testEditsDuringAnUploadStayMarked() throws {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let before = Date()
        try repository.apply([transaction("a:1"), transaction("a:2")], refreshedAccountIDs: [], now: before)
        XCTAssertEqual(repository.cloudDirty().count, 2)

        // a:2 changes while the upload of the earlier version is in flight.
        try repository.apply([transaction("a:2")], refreshedAccountIDs: [], now: before.addingTimeInterval(5))
        repository.markCloudSynced(ids: ["a:1", "a:2"], at: before.addingTimeInterval(1))

        XCTAssertEqual(repository.cloudDirty().map(\.id), ["a:2"])
    }

    func testCalendarBookkeepingDoesNotMarkVisitsForUpload() throws {
        let repository = VisitRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let visit = try XCTUnwrap(repository.record(VisitEvent(arrival: Date(), departure: Date(), latitude: 51.5, longitude: -0.1,
                                                               horizontalAccuracy: 10)))
        repository.markCloudSynced(ids: [visit.id], at: Date().addingTimeInterval(1))
        XCTAssertTrue(repository.cloudDirty().isEmpty)

        repository.markSynced(visit, eventID: "dl1", hash: "h")
        repository.resetSyncState()

        XCTAssertTrue(repository.cloudDirty().isEmpty, "Calendar state is local to this device")
        try repository.applyPlace(nil, to: visit)
        XCTAssertEqual(repository.cloudDirty().count, 1, "A real change is")
    }

    func testPendingDeletionsAreKeptInTheStoreWithoutDuplicates() {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        repository.addPendingDeletions([transaction("a:1"), transaction("a:2")], at: Date(timeIntervalSince1970: 1))
        repository.addPendingDeletions([transaction("a:1")], at: Date(timeIntervalSince1970: 2))

        XCTAssertEqual(repository.pendingDeletions().map(\.transaction.id), ["a:2", "a:1"], "Oldest first, a:1 replaced")
        repository.removePendingDeletions(ids: ["a:2"])
        XCTAssertEqual(repository.pendingDeletions().map(\.transaction.id), ["a:1"])
    }
}
