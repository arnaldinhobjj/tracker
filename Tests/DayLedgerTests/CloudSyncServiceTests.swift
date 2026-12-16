import AccountKit
import LocationKit
import SecureStore
import SharedModels
import XCTest
@testable import DayLedger

final class CloudMergeTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000)
    let t1 = Date(timeIntervalSince1970: 2_000)
    let t2 = Date(timeIntervalSince1970: 3_000)

    func testDirtiness() {
        XCTAssertTrue(CloudMerge.isDirty(updatedAt: t0, syncedAt: nil), "Never synced")
        XCTAssertTrue(CloudMerge.isDirty(updatedAt: t1, syncedAt: t0), "Changed since")
        XCTAssertFalse(CloudMerge.isDirty(updatedAt: t0, syncedAt: t1))
        XCTAssertFalse(CloudMerge.isDirty(updatedAt: t1, syncedAt: t1))
    }

    func testRemoteWinsOverUntouchedOrMissingLocalRows() {
        XCTAssertTrue(CloudMerge.shouldApplyRemote(remoteUpdatedAt: t0, localUpdatedAt: nil, localSyncedAt: nil, localExists: false))
        XCTAssertTrue(CloudMerge.shouldApplyRemote(remoteUpdatedAt: t0, localUpdatedAt: t1, localSyncedAt: t2, localExists: true))
    }

    func testLastWriteWinsWhenBothChanged() {
        // Local edit at t1 not yet pushed (synced at t0).
        XCTAssertTrue(CloudMerge.shouldApplyRemote(remoteUpdatedAt: t2, localUpdatedAt: t1, localSyncedAt: t0, localExists: true))
        XCTAssertFalse(CloudMerge.shouldApplyRemote(remoteUpdatedAt: t0, localUpdatedAt: t1, localSyncedAt: t0, localExists: true))
        XCTAssertTrue(CloudMerge.shouldApplyRemote(remoteUpdatedAt: t1, localUpdatedAt: t1, localSyncedAt: t0, localExists: true), "Ties go to the server")
        XCTAssertFalse(CloudMerge.shouldApplyRemote(remoteUpdatedAt: nil, localUpdatedAt: t1, localSyncedAt: t0, localExists: true))
    }

    func testSettingsActions() {
        // Nothing on the server yet: push.
        XCTAssertEqual(CloudMerge.settingsAction(localChangedAt: nil, lastPushedAt: nil, remoteUpdatedAt: nil, remoteExists: false, remoteDiffers: true), .push)
        // New device, untouched settings: take the account's.
        XCTAssertEqual(CloudMerge.settingsAction(localChangedAt: nil, lastPushedAt: nil, remoteUpdatedAt: t1, remoteExists: true, remoteDiffers: true), .applyRemote)
        // Local edit newer than the server's: push.
        XCTAssertEqual(CloudMerge.settingsAction(localChangedAt: t2, lastPushedAt: t0, remoteUpdatedAt: t1, remoteExists: true, remoteDiffers: true), .push)
        // Server newer than the local edit: take it.
        XCTAssertEqual(CloudMerge.settingsAction(localChangedAt: t1, lastPushedAt: t0, remoteUpdatedAt: t2, remoteExists: true, remoteDiffers: true), .applyRemote)
        // In step.
        XCTAssertEqual(CloudMerge.settingsAction(localChangedAt: t0, lastPushedAt: t1, remoteUpdatedAt: t1, remoteExists: true, remoteDiffers: false), .none)
    }
}

@MainActor
final class CloudSyncServiceTests: XCTestCase {
    let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    /// The account's key, already on this device (as if from iCloud Keychain).
    let key = SyncKey(data: Data(repeating: 9, count: 32))!

    private struct Harness {
        let service: CloudSyncService
        let transactions: TransactionRepository
        let visits: VisitRepository
        let goals: GoalRepository
        let settings: AppSettings
        let defaults: UserDefaults
        let keyStore: InMemorySecureStore
        let http: StubHTTPClient
    }

    private func makeHarness(canWrite: Bool, keyOnDevice: Bool = true) -> Harness {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let transactions = TransactionRepository(container: container)
        let visits = VisitRepository(container: container)
        let goals = GoalRepository(container: container)
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        // The user's categories live beside the other preferences (a fresh, empty list).
        CustomCategories.load(from: defaults)
        let settings = AppSettings(defaults: defaults)
        let http = StubHTTPClient()
        let keyStore = InMemorySecureStore()
        if keyOnDevice {
            try? keyStore.set(key.data, for: SecureStoreKey.syncKey(userID: userID, keyID: key.id))
        }
        let auth = MockAuthService(session: MockAuthService.makeSession(userID: userID))
        let rest = SupabaseRESTClient(configuration: SupabaseConfiguration(urlString: "https://abc.supabase.co", anonKey: "anon"), tokens: auth, http: http)
        let service = CloudSyncService(rest: rest, keys: SyncKeyManager(store: keyStore), transactions: transactions, visits: visits,
                                       goals: goals, settings: settings, defaults: defaults)
        let userID = self.userID
        service.currentUserID = { userID }
        service.canWrite = { canWrite }
        return Harness(service: service, transactions: transactions, visits: visits, goals: goals, settings: settings, defaults: defaults,
                       keyStore: keyStore, http: http)
    }

    override func tearDown() async throws {
        // The list of categories is shared by the whole process: leave it empty for other tests.
        CustomCategories.replace(with: [])
    }

    /// Replies for one sync run: the key registry, then the five tables.
    private func stubRun(_ h: Harness, transactions: String = "[]", visits: String = "[]", settings: String = "[]",
                         goals: String = "[]", categories: String = "[]") {
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/custom_categories", body: categories)
        h.http.on("/rest/v1/transactions", body: transactions)
        h.http.on("/rest/v1/visits", body: visits)
        h.http.on("/rest/v1/user_settings", body: settings)
        h.http.on("/rest/v1/savings_goals", body: goals)
        h.http.on("/rest/v1/merchant_renames", body: "[]")
    }

    private func transaction(_ id: String, pending: Bool = false, at date: Date = Date()) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Costa Coffee", rawDescription: "COSTA", amountMinor: 340, direction: .debit,
                        bankCategory: "PURCHASE", category: .coffee, timestamp: date, hasTime: true, isPending: pending)
    }

    /// A row as an older app version wrote it: plaintext columns, no payload.
    private func legacyRowJSON(_ id: String, merchant: String = "Pret", updatedAt: String, deletedAt: String? = nil) -> String {
        let deleted = deletedAt.map { "\"\($0)\"" } ?? "null"
        return #"{"user_id":"\#(userID.uuidString.lowercased())","id":"\#(id)","account_id":"a","merchant":"\#(merchant)","raw_description":"PRET","amount_minor":645,"currency":"GBP","direction":"debit","bank_category":"PURCHASE","category":"eatingOut","occurred_at":"\#(ISO8601.string(from: Date()))","has_time":true,"is_pending":false,"key_id":null,"payload":null,"updated_at":"\#(updatedAt)","deleted_at":\#(deleted)}"#
    }

    /// A row as the server returns it after another device uploaded it encrypted.
    private func encryptedRowJSON(_ transaction: BankTransaction, updatedAt: String, sealedWith sealKey: SyncKey? = nil) throws -> String {
        let row = try TransactionSyncRow(stored: transaction, userID: userID).sealing(with: sealKey ?? key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["updated_at"] = updatedAt
        return String(data: try JSONSerialization.data(withJSONObject: json), encoding: .utf8)!
    }

    private func pushedRows(_ h: Harness, table: String) throws -> [[String: Any]] {
        try h.http.requests.filter { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/\(table)" }.flatMap { request in
            try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [[String: Any]])
        }
    }

    private func decrypt(_ row: [String: Any]) throws -> TransactionSyncContent? {
        var json = row
        json["updated_at"] = "2026-01-01T00:00:00Z"
        let decoded = try JSONDecoder().decode(TransactionSyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        return try decoded.opening(with: key).content
    }

    private func far(_ offset: TimeInterval) -> String {
        ISO8601.string(from: Date().addingTimeInterval(offset))
    }

    func testPullsAndDecryptsRemoteRowsThenPushesLocalChangesEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        try h.transactions.apply([transaction("a:local")], refreshedAccountIDs: [])
        var remote = transaction("a:remote")
        remote.merchant = "Pret"

        let remoteJSON = try encryptedRowJSON(remote, updatedAt: far(-60))
        stubRun(h, transactions: "[\(remoteJSON)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertEqual(h.service.encryptionStatus, .ready)
        let today = h.transactions.transactions(on: Date())
        XCTAssertEqual(today.map(\.id).sorted(), ["a:local", "a:remote"])
        XCTAssertEqual(today.first { $0.id == "a:remote" }?.merchant, "Pret", "Decrypted")

        let rows = try pushedRows(h, table: "transactions")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["a:local"], "Pulled rows aren't pushed back")
        XCTAssertEqual(rows.first?["user_id"] as? String, userID.uuidString.lowercased())
        XCTAssertEqual(rows.first?["key_id"] as? String, key.id)
        XCTAssertTrue(rows.first?["merchant"] is NSNull, "No plaintext is uploaded")
        XCTAssertEqual(try decrypt(XCTUnwrap(rows.first))?.merchant, "Costa Coffee")
        let body = String(data: try XCTUnwrap(h.http.requests.last { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/transactions" }?.httpBody), encoding: .utf8)
        XCTAssertFalse(body?.contains("Costa") ?? true)
        XCTAssertTrue(h.transactions.cloudDirty().isEmpty)

        // The cursor is kept: the next pull continues after the last row.
        stubRun(h, settings: #"[{"user_id":"\#(userID.uuidString.lowercased())","settings":{"locationLogging":false,"calendarWriting":false,"onlyNamedPlaces":true,"minimumVisitMinutes":5,"aiAssistant":false},"updated_at":"\#(far(0))"}]"#)
        await h.service.sync()
        let secondPull = try XCTUnwrap(h.http.requests.last(where: { $0.httpMethod == "GET" && $0.url?.path == "/rest/v1/transactions" }))
        let orFilter = URLComponents(url: secondPull.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "or" }?.value
        XCTAssertTrue(orFilter?.contains("id.gt.\"a:remote\"") == true, orFilter ?? "no cursor")
    }

    func testASplitPaymentsPartsSyncEncryptedInsideItsRow() async throws {
        let h = makeHarness(canWrite: true)
        try h.transactions.apply([transaction("a:local")], refreshedAccountIDs: [])
        let split = TransactionSplit(parts: [.init(amountMinor: 240, category: .coffee), .init(amountMinor: 100, category: .eatingOut)])
        try h.transactions.setSplit(split, forTransactionID: "a:local")
        // Another device split this one into three.
        var remote = transaction("a:remote")
        remote.merchant = "Pret"
        let remoteSplit = TransactionSplitSyncContent(parts: [.init(amountMinor: 140, category: "coffee"),
                                                              .init(amountMinor: 100, category: "eatingOut"),
                                                              .init(amountMinor: 100, category: "other")])
        var remoteRow = TransactionSyncRow(stored: remote, userID: userID)
        remoteRow.content?.split = remoteSplit
        let sealed = try remoteRow.sealing(with: key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sealed)) as? [String: Any])
        json["updated_at"] = far(-60)
        stubRun(h, transactions: "[\(String(data: try JSONSerialization.data(withJSONObject: json), encoding: .utf8)!)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        let rows = try pushedRows(h, table: "transactions")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["a:local"])
        XCTAssertEqual(try decrypt(XCTUnwrap(rows.first))?.split, split.syncContent)
        let body = String(data: try XCTUnwrap(h.http.requests.last { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/transactions" }?.httpBody), encoding: .utf8)
        XCTAssertFalse(body?.contains("eatingOut") ?? true, "The parts are sealed too")

        XCTAssertEqual(h.transactions.split(forTransactionID: "a:remote")?.parts.map(\.amountMinor), [140, 100, 100])
        XCTAssertEqual(h.transactions.transactions(on: Date()).map(\.id).sorted(),
                       ["a:local#1", "a:local#2", "a:remote#1", "a:remote#2", "a:remote#3"])
    }

    func testLegacyPlaintextRowsAreReuploadedEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        stubRun(h, transactions: "[\(legacyRowJSON("a:old", updatedAt: far(-60)))]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertEqual(h.transactions.transactions(on: Date()).first?.merchant, "Pret")
        let rows = try pushedRows(h, table: "transactions")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["a:old"], "The plaintext copy is replaced by an encrypted one")
        XCTAssertTrue(rows.first?["merchant"] is NSNull)
        XCTAssertEqual(try decrypt(XCTUnwrap(rows.first))?.merchant, "Pret")
        XCTAssertTrue(h.transactions.cloudDirty().isEmpty)
    }

    func testFirstEncryptedSyncAfterUpgradeRereadsEverything() async throws {
        let h = makeHarness(canWrite: false)
        // An old cursor from a version without encryption.
        let cursor = try JSONEncoder().encode(SyncCursor(updatedAt: far(-600), id: "a:seen"))
        h.defaults.set(cursor, forKey: "cloud.cursor.\(userID.uuidString).transactions")
        h.defaults.set(cursor, forKey: "cloud.cursor.\(userID.uuidString).visits")
        stubRun(h)

        await h.service.sync()

        let pulls = h.http.requests.filter { $0.httpMethod == "GET" && ($0.url?.path == "/rest/v1/transactions" || $0.url?.path == "/rest/v1/visits") }
        XCTAssertEqual(pulls.count, 2)
        for pull in pulls {
            let items = URLComponents(url: pull.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertNil(items.first { $0.name == "or" }, "Pulled from the start, to find plaintext rows")
        }
        XCTAssertEqual(h.defaults.string(forKey: "cloud.keyID.\(userID.uuidString)"), key.id)
    }

    func testWithoutTheKeyNothingIsReadOrWritten() async throws {
        let h = makeHarness(canWrite: true, keyOnDevice: false)
        try h.transactions.apply([transaction("a:local")], refreshedAccountIDs: [])
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(String(repeating: "c", count: 32))"}]"#)

        await h.service.sync()

        XCTAssertEqual(h.service.encryptionStatus, .waitingForKey)
        XCTAssertNil(h.service.error)
        XCTAssertFalse(h.http.requests.contains { $0.url?.path == "/rest/v1/transactions" }, "No data sync without the key")
        XCTAssertFalse(h.http.requests.contains { $0.url?.path == "/rest/v1/sync_keys" && $0.httpMethod == "POST" }, "Never a competing key")
        XCTAssertEqual(h.transactions.cloudDirty().count, 1, "Local changes wait for the key")
    }

    func testRowsSealedWithAnotherKeyAreSkippedButTheirDeletionsApply() async throws {
        let h = makeHarness(canWrite: false)
        try h.transactions.apply([transaction("a:gone")], refreshedAccountIDs: [])
        h.transactions.markCloudSynced(ids: ["a:gone"], at: Date().addingTimeInterval(1))
        let other = SyncKey.generate()
        var deleted = transaction("a:gone")
        deleted.merchant = "x"
        let tombstone = try TransactionSyncRow(stored: deleted, userID: userID, deletedAt: Date()).sealing(with: other)
        var tombstoneJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(tombstone)) as? [String: Any])
        tombstoneJSON["updated_at"] = far(30)
        let unreadable = try encryptedRowJSON(transaction("a:foreign"), updatedAt: far(31), sealedWith: other)
        let tombstoneText = String(data: try JSONSerialization.data(withJSONObject: tombstoneJSON), encoding: .utf8)!
        stubRun(h, transactions: "[\(tombstoneText),\(unreadable)]")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertTrue(h.transactions.allStored().isEmpty, "Deletion applied, unreadable row skipped")
    }

    func testSoftDeletedRemoteRowsAreRemovedLocally() async throws {
        let h = makeHarness(canWrite: false)
        try h.transactions.apply([transaction("a:gone")], refreshedAccountIDs: [])
        h.transactions.markCloudSynced(ids: ["a:gone"], at: Date().addingTimeInterval(1))
        stubRun(h, transactions: "[\(legacyRowJSON("a:gone", updatedAt: far(30), deletedAt: far(30)))]")
        h.http.on("/rest/v1/transactions", status: 204, body: "")

        await h.service.sync()

        XCTAssertTrue(h.transactions.transactions(on: Date()).isEmpty)
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" }, "No writes without a subscription")
        // The plaintext tombstone left by an older version is hard-deleted (no subscription).
        let delete = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "DELETE" })
        let items = URLComponents(url: delete.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "id" }?.value, #"in.("a:gone")"#)
    }

    func testNewerLocalEditSurvivesOlderRemoteVersion() async throws {
        let h = makeHarness(canWrite: false)
        try h.transactions.apply([transaction("a:1")], refreshedAccountIDs: [])
        // Unpushed local version (updated just now) vs a remote one written an hour ago.
        stubRun(h, transactions: "[\(legacyRowJSON("a:1", merchant: "Older", updatedAt: far(-3_600)))]")

        await h.service.sync()

        XCTAssertEqual(h.transactions.transactions(on: Date()).first?.merchant, "Costa Coffee")
    }

    func testLocalDeletionIsSoftWithSubscriptionAndHardWithout() async throws {
        for canWrite in [true, false] {
            let h = makeHarness(canWrite: canWrite)
            // A pending transaction settles under a new id: the pending one is deleted locally.
            try h.transactions.apply([transaction("a:pending:1", pending: true)], refreshedAccountIDs: ["a"])
            try h.transactions.apply([transaction("a:1")], refreshedAccountIDs: ["a"])

            stubRun(h)
            h.http.on("/rest/v1/user_settings", status: 201, body: "")
            h.http.on("/rest/v1/transactions", status: canWrite ? 201 : 204, body: "")
            h.http.on("/rest/v1/transactions", status: 201, body: "")

            await h.service.sync()
            XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")

            if canWrite {
                let firstPost = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/transactions" })
                let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(firstPost.httpBody)) as? [[String: Any]])
                XCTAssertEqual(rows.first?["id"] as? String, "a:pending:1")
                XCTAssertNotNil(rows.first?["deleted_at"] as? String, "Soft delete")
                XCTAssertTrue(rows.first?["merchant"] is NSNull, "Tombstones are encrypted too")
                XCTAssertEqual(rows.first?["user_id"] as? String, userID.uuidString.lowercased())
            } else {
                let delete = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "DELETE" })
                let items = URLComponents(url: delete.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                XCTAssertEqual(items.first { $0.name == "user_id" }?.value, "eq.\(userID.uuidString.lowercased())")
                XCTAssertEqual(items.first { $0.name == "id" }?.value, #"in.("a:pending:1")"#)
                XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" }, "Lapsed users can't upsert")
            }
        }
    }

    func testPendingDeletionsQueuedByEarlierVersionsMoveIntoTheStore() throws {
        let h = makeHarness(canWrite: true)
        // Before encryption: plaintext sync rows in UserDefaults.
        let legacy = "[\(legacyRowJSON("a:pending:old", updatedAt: far(0), deletedAt: far(0)))]"
        h.defaults.set(Data(legacy.utf8), forKey: "cloud.pendingDeletes.transactions")
        // Sprint 1: `{transaction, deletedAt}` in UserDefaults.
        struct Sprint1Entry: Encodable { var transaction: BankTransaction; var deletedAt: Date }
        let sprint1 = try JSONEncoder().encode([Sprint1Entry(transaction: transaction("a:pending:s1"), deletedAt: Date())])
        h.defaults.set(sprint1, forKey: "cloud.pendingDeletes.v2")

        let pending = h.service.pendingTombstones()

        XCTAssertEqual(Set(pending.map(\.transaction.id)), ["a:pending:old", "a:pending:s1"])
        XCTAssertNil(h.defaults.data(forKey: "cloud.pendingDeletes.transactions"), "Moved once")
        XCTAssertNil(h.defaults.data(forKey: "cloud.pendingDeletes.v2"), "Moved once")
        XCTAssertEqual(Set(h.transactions.pendingDeletions().map(\.transaction.id)), ["a:pending:old", "a:pending:s1"], "Now in SwiftData")
        XCTAssertEqual(h.service.pendingTombstones().count, 2)
    }

    func testAnInterruptedPullResumesAfterTheLastAppliedPage() async throws {
        let h = makeHarness(canWrite: false)
        let updatedAt = far(-60)
        let page = (0..<SupabaseRESTClient.pageSize).map { legacyRowJSON(String(format: "a:%03d", $0), updatedAt: updatedAt) }
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/custom_categories", body: "[]")
        h.http.on("/rest/v1/transactions", body: "[\(page.joined(separator: ","))]")
        // The second page never arrives (connection lost).

        await h.service.sync()

        XCTAssertEqual(h.transactions.allStored().count, SupabaseRESTClient.pageSize, "The first page was applied")
        let saved = try XCTUnwrap(h.defaults.data(forKey: "cloud.cursor.\(userID.uuidString).transactions"))
        let cursor = try JSONDecoder().decode(SyncCursor.self, from: saved)
        XCTAssertEqual(cursor.id, String(format: "a:%03d", SupabaseRESTClient.pageSize - 1), "Next time starts after it")
    }

    func testSignedOutDoesNothing() async {
        let h = makeHarness(canWrite: true)
        h.service.currentUserID = { nil }
        await h.service.sync()
        XCTAssertTrue(h.http.requests.isEmpty)
    }

    // MARK: Visit sync (opt-in)

    private func recordVisit(_ h: Harness) throws {
        let arrival = Date().addingTimeInterval(-3_600)
        try h.visits.record(VisitEvent(arrival: arrival, departure: arrival.addingTimeInterval(1_800), latitude: 51.5, longitude: -0.12,
                                       horizontalAccuracy: 20))
    }

    func testVisitsAreNotUploadedUnlessVisitSyncIsOn() async throws {
        let h = makeHarness(canWrite: true)
        try recordVisit(h)
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/visits" })
    }

    func testVisitsAreUploadedEncryptedWhenVisitSyncIsOn() async throws {
        let h = makeHarness(canWrite: true)
        h.settings.visitSyncEnabled = true
        try recordVisit(h)
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/visits", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        let rows = try pushedRows(h, table: "visits")
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.first?["latitude"] is NSNull, "No coordinates leave the device in plaintext")
        XCTAssertEqual(rows.first?["key_id"] as? String, key.id)
        XCTAssertTrue(h.visits.cloudDirty().isEmpty)
    }

    func testLegacyVisitsInTheAccountWaitForTheUsersDecision() async throws {
        let h = makeHarness(canWrite: true)
        let legacyVisit = #"{"user_id":"\#(userID.uuidString.lowercased())","id":"v-old","arrival":"2026-11-18T08:00:00Z","departure":null,"latitude":51.5,"longitude":-0.1,"place_name":"Costa","place_category":null,"is_named_place":true,"is_resolved":true,"calendar_event_id":null,"calendar_content_hash":null,"calendar_synced_at":null,"key_id":null,"payload":null,"updated_at":"\#(far(-60))","deleted_at":null}"#
        stubRun(h, visits: "[\(legacyVisit)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertTrue(h.service.hasLegacyVisitsInCloud)
        XCTAssertEqual(h.visits.allVisits().first?.placeName, "Costa", "Kept locally")
        XCTAssertFalse(h.http.requests.contains { $0.url?.path == "/rest/v1/visits" && $0.httpMethod != "GET" },
                       "Neither re-uploaded nor deleted until the user chooses")

        // Choice 1: remove them from the account.
        h.http.on("/rest/v1/visits", status: 204, body: "")
        try await h.service.disableVisitSyncAndRemoveFromCloud()
        let delete = try XCTUnwrap(h.http.requests.last { $0.httpMethod == "DELETE" && $0.url?.path == "/rest/v1/visits" })
        let items = URLComponents(url: delete.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "user_id" }?.value, "eq.\(userID.uuidString.lowercased())")
        XCTAssertFalse(h.service.hasLegacyVisitsInCloud)
        XCTAssertFalse(h.settings.visitSyncEnabled)
        XCTAssertEqual(h.visits.allVisits().count, 1, "Visits on this iPhone stay")
    }

    func testKeepingLegacyVisitsReuploadsThemEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        let legacyVisit = #"{"user_id":"\#(userID.uuidString.lowercased())","id":"v-old","arrival":"2026-11-18T08:00:00Z","departure":null,"latitude":51.5,"longitude":-0.1,"place_name":"Costa","place_category":null,"is_named_place":true,"is_resolved":true,"calendar_event_id":null,"calendar_content_hash":null,"calendar_synced_at":null,"key_id":null,"payload":null,"updated_at":"\#(far(-60))","deleted_at":null}"#
        stubRun(h, visits: "[\(legacyVisit)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        await h.service.sync()
        XCTAssertTrue(h.service.hasLegacyVisitsInCloud)

        // Choice 2: keep them, with visit sync on.
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/visits", status: 201, body: "")
        await h.service.enableVisitSync()

        let rows = try pushedRows(h, table: "visits")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["v-old"])
        XCTAssertTrue(rows.first?["latitude"] is NSNull)
        XCTAssertFalse(h.service.hasLegacyVisitsInCloud)
    }

    func testStartingOverDeletesTheCloudCopyAndRegistersANewKey() async throws {
        let h = makeHarness(canWrite: true, keyOnDevice: false)
        try h.transactions.apply([transaction("a:1")], refreshedAccountIDs: [])
        h.transactions.markCloudSynced(ids: ["a:1"], at: Date().addingTimeInterval(1))
        h.http.on("/rest/v1/transactions", status: 204, body: "")
        h.http.on("/rest/v1/visits", status: 204, body: "")
        h.http.on("/rest/v1/savings_goals", status: 204, body: "")
        h.http.on("/rest/v1/custom_categories", status: 204, body: "")
        h.http.on("/rest/v1/merchant_renames", status: 204, body: "")
        h.http.on("/rest/v1/sync_keys", status: 204, body: "")
        // The sync that follows: no key is registered any more, so this device creates and
        // registers one. (Its read-back isn't stubbed, so that run stops there, as if offline.)
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/sync_keys", body: "[]")
        h.http.on("/rest/v1/sync_keys", status: 201, body: "")

        try await h.service.startEncryptionOver()

        let deletes = h.http.requests.filter { $0.httpMethod == "DELETE" }.compactMap(\.url?.path)
        XCTAssertEqual(deletes, ["/rest/v1/transactions", "/rest/v1/visits", "/rest/v1/savings_goals", "/rest/v1/custom_categories",
                                 "/rest/v1/merchant_renames", "/rest/v1/sync_keys"])
        XCTAssertTrue(h.http.requests.contains { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/sync_keys" }, "A new key is registered")
        XCTAssertEqual(h.transactions.cloudDirty().count, 1, "Everything here will be uploaded again with the new key")
        XCTAssertEqual(h.service.recoveryStatus, .notSetUp, "The recovery copy went with the old key")
    }

    // MARK: Savings goals

    private let holiday = SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000,
                                      targetDate: Date(timeIntervalSince1970: 1_800_000_000))

    /// A goal row as the server returns it after another device uploaded it.
    private func goalRowJSON(_ goal: SavingsGoal, updatedAt: String, deletedAt: Date? = nil, sealedWith sealKey: SyncKey? = nil) throws -> String {
        let row = try GoalSyncRow(stored: goal, userID: userID, deletedAt: deletedAt).sealing(with: sealKey ?? key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["updated_at"] = updatedAt
        return String(data: try JSONSerialization.data(withJSONObject: json), encoding: .utf8)!
    }

    private func decryptGoal(_ row: [String: Any]) throws -> GoalSyncContent? {
        var json = row
        json["updated_at"] = "2026-01-01T00:00:00Z"
        let decoded = try JSONDecoder().decode(GoalSyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        return try decoded.opening(with: key).content
    }

    func testGoalsArePulledDecryptedAndLocalGoalsPushedEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        let local = SavingsGoal(id: "g-local", name: "Rainy day", targetMinor: 50_000)
        try h.goals.save(local)
        let remoteGoal = try goalRowJSON(holiday, updatedAt: far(-60))
        stubRun(h, goals: "[\(remoteGoal)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/savings_goals", status: 201, body: "")
        var refreshed = false
        h.service.onDataChanged = { refreshed = true }

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertNotNil(h.service.lastSync)
        XCTAssertEqual(h.goals.goals(), [holiday, local], "The other device's goal arrived")
        XCTAssertTrue(refreshed, "Screens are told the goals changed")
        let rows = try pushedRows(h, table: "savings_goals")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["g-local"], "Only the goal the account lacks is uploaded")
        XCTAssertEqual(Set(rows[0].keys), ["user_id", "id", "key_id", "payload", "deleted_at"], "No plaintext columns")
        XCTAssertEqual(rows[0]["key_id"] as? String, key.id)
        XCTAssertTrue(rows[0]["deleted_at"] is NSNull)
        XCTAssertFalse(String(describing: rows[0]["payload"]).contains("Rainy"))
        XCTAssertEqual(try decryptGoal(rows[0])?.name, "Rainy day")
        XCTAssertTrue(h.goals.cloudDirty().isEmpty, "Both goals now match the account")

        // The next sync has nothing to send.
        stubRun(h)
        await h.service.sync()
        XCTAssertEqual(try pushedRows(h, table: "savings_goals").count, 1)
    }

    func testAnEditedGoalIsUploadedAgain() async throws {
        let h = makeHarness(canWrite: true)
        try h.goals.save(holiday)
        h.goals.markCloudSynced(ids: ["g1"], at: Date().addingTimeInterval(1))
        XCTAssertTrue(h.goals.cloudDirty().isEmpty)
        var changed = holiday
        changed.savedMinor = 45_000
        try h.goals.save(changed, now: Date().addingTimeInterval(5))
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/savings_goals", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertEqual(try decryptGoal(XCTUnwrap(pushedRows(h, table: "savings_goals").first))?.savedMinor, 45_000)
    }

    func testGoalsAreReadButNotUploadedWithoutASubscription() async throws {
        let h = makeHarness(canWrite: false)
        try h.goals.save(SavingsGoal(id: "g-local", name: "Rainy day", targetMinor: 50_000))
        let remoteGoal = try goalRowJSON(holiday, updatedAt: far(-60))
        stubRun(h, goals: "[\(remoteGoal)]")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertEqual(h.goals.goals().map(\.id), ["g1", "g-local"], "Reading needs only an account")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" }, "Lapsed users can't upsert")
        XCTAssertEqual(h.goals.cloudDirty().map(\.id), ["g-local"], "Still waiting to be uploaded")
    }

    func testAGoalDeletedOnAnotherDeviceIsRemovedHere() async throws {
        let h = makeHarness(canWrite: true)
        try h.goals.save(holiday)
        h.goals.markCloudSynced(ids: ["g1"], at: Date().addingTimeInterval(1))
        let empty = SavingsGoal(id: "g1", name: "", targetMinor: 0)
        // The second tombstone was sealed with a key this device doesn't have: it still applies.
        try h.goals.save(SavingsGoal(id: "g2", name: "Car", targetMinor: 900_000))
        h.goals.markCloudSynced(ids: ["g2"], at: Date().addingTimeInterval(1))
        let otherKey = SyncKey(data: Data(repeating: 3, count: 32))!
        let otherTombstone = try goalRowJSON(SavingsGoal(id: "g2", name: "", targetMinor: 0), updatedAt: far(31), deletedAt: Date(),
                                             sealedWith: otherKey)
        let tombstone = try goalRowJSON(empty, updatedAt: far(30), deletedAt: Date())
        stubRun(h, goals: "[\(tombstone),\(otherTombstone)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertTrue(h.goals.goals().isEmpty)
        XCTAssertTrue(h.service.pendingGoalDeletions().isEmpty, "A deletion that came from the account isn't sent back")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/savings_goals" })
    }

    func testANewerLocalGoalEditSurvivesAnOlderRemoteVersion() async throws {
        let h = makeHarness(canWrite: true)
        try h.goals.save(holiday)
        var older = holiday
        older.name = "Older"
        let remoteGoal = try goalRowJSON(older, updatedAt: far(-3_600))
        stubRun(h, goals: "[\(remoteGoal)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/savings_goals", status: 201, body: "")

        await h.service.sync()

        XCTAssertEqual(h.goals.goal(id: "g1")?.name, "Holiday")
        XCTAssertEqual(try decryptGoal(XCTUnwrap(pushedRows(h, table: "savings_goals").first))?.name, "Holiday", "And replaces the older copy")
    }

    func testGoalsSealedWithAnotherKeyAreSkipped() async throws {
        let h = makeHarness(canWrite: true)
        let otherKey = SyncKey(data: Data(repeating: 3, count: 32))!
        let remoteGoal = try goalRowJSON(holiday, updatedAt: far(-60), sealedWith: otherKey)
        stubRun(h, goals: "[\(remoteGoal)]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertTrue(h.goals.goals().isEmpty)
    }

    func testDeletingAGoalIsSoftWithSubscriptionAndHardWithout() async throws {
        for canWrite in [true, false] {
            let h = makeHarness(canWrite: canWrite)
            try h.goals.save(holiday)
            h.goals.markCloudSynced(ids: ["g1"], at: Date().addingTimeInterval(1))
            try h.goals.delete(id: "g1")
            XCTAssertEqual(Array(h.service.pendingGoalDeletions().keys), ["g1"])
            // The account still has the goal: the pulled copy must not bring it back.
            let remoteGoal = try goalRowJSON(holiday, updatedAt: far(-60))
            stubRun(h, goals: "[\(remoteGoal)]")
            h.http.on("/rest/v1/user_settings", status: 201, body: "")
            h.http.on("/rest/v1/savings_goals", status: canWrite ? 201 : 204, body: "")

            await h.service.sync()

            XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
            XCTAssertTrue(h.goals.goals().isEmpty, "The deleted goal stays deleted")
            XCTAssertTrue(h.service.pendingGoalDeletions().isEmpty, "The deletion reached the account")
            if canWrite {
                let rows = try pushedRows(h, table: "savings_goals")
                XCTAssertEqual(rows.map { $0["id"] as? String }, ["g1"])
                XCTAssertNotNil(rows[0]["deleted_at"] as? String, "Soft delete, so other devices learn about it")
                XCTAssertEqual(try decryptGoal(rows[0]), GoalSyncContent(name: "", targetMinor: 0, savedMinor: 0, targetDate: nil),
                               "The tombstone keeps nothing of the goal")
            } else {
                let delete = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "DELETE" })
                XCTAssertEqual(delete.url?.path, "/rest/v1/savings_goals")
                let items = URLComponents(url: delete.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                XCTAssertEqual(items.first { $0.name == "user_id" }?.value, "eq.\(userID.uuidString.lowercased())")
                XCTAssertEqual(items.first { $0.name == "id" }?.value, #"in.("g1")"#)
                XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" }, "Lapsed users can't upsert")
            }
        }
    }

    func testAGoalDeletionWaitsWhileTheUploadFails() async throws {
        let h = makeHarness(canWrite: true)
        try h.goals.save(holiday)
        try h.goals.delete(id: "g1")
        // The tombstone upload isn't stubbed: the run stops there, as if offline.
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertEqual(Array(h.service.pendingGoalDeletions().keys), ["g1"], "Sent again at the next sync")
    }

    func testAMissingGoalsTableDoesNotStopTransactionsSyncing() async throws {
        let h = makeHarness(canWrite: true)
        try h.transactions.apply([transaction("a:local")], refreshedAccountIDs: [])
        try h.goals.save(holiday)
        // The backend without the goals migration: PostgREST answers 404 for the table.
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/custom_categories", body: "[]")
        h.http.on("/rest/v1/transactions", body: "[]")
        h.http.on("/rest/v1/visits", body: "[]")
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")
        h.http.on("/rest/v1/savings_goals", status: 404, body: #"{"code":"PGRST205","message":"Could not find the table"}"#)

        await h.service.sync()

        XCTAssertEqual(try pushedRows(h, table: "transactions").count, 1, "Transactions were uploaded first")
        XCTAssertTrue(h.transactions.cloudDirty().isEmpty)
        XCTAssertEqual(h.goals.cloudDirty().map(\.id), ["g1"], "The goal waits for the table")
    }

    func testStartingOverUploadsGoalsAgainAndDropsQueuedDeletions() async throws {
        let h = makeHarness(canWrite: true, keyOnDevice: false)
        try h.goals.save(holiday)
        h.goals.markCloudSynced(ids: ["g1"], at: Date().addingTimeInterval(1))
        try h.goals.save(SavingsGoal(id: "g2", name: "Car", targetMinor: 900_000))
        try h.goals.delete(id: "g2")
        h.http.on("/rest/v1/transactions", status: 204, body: "")
        h.http.on("/rest/v1/visits", status: 204, body: "")
        h.http.on("/rest/v1/savings_goals", status: 204, body: "")
        h.http.on("/rest/v1/custom_categories", status: 204, body: "")
        h.http.on("/rest/v1/sync_keys", status: 204, body: "")

        try await h.service.startEncryptionOver()

        XCTAssertEqual(h.goals.cloudDirty().map(\.id), ["g1"], "Uploaded again with the new key")
        XCTAssertTrue(h.service.pendingGoalDeletions().isEmpty, "The account's goals were all deleted")
    }

    // MARK: Custom categories

    private let pets = CustomCategory(id: "custom-pets", name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)
    private let gym = CustomCategory(id: "custom-gym", name: "Gym", symbolName: "dumbbell", colorHex: 0x0090FF)

    /// A category row as the server returns it after another device uploaded it.
    private func categoryRowJSON(_ category: CustomCategory, updatedAt: String, deletedAt: Date? = nil) throws -> String {
        let row = try CustomCategorySyncRow(userID: userID, id: category.id, content: CustomCategorySyncContent(
            name: deletedAt == nil ? category.name : "", symbolName: category.symbolName, colorHex: category.colorHex
        ), deletedAt: deletedAt).sealing(with: key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(row)) as? [String: Any])
        json["updated_at"] = updatedAt
        return String(data: try JSONSerialization.data(withJSONObject: json), encoding: .utf8)!
    }

    private func decryptCategory(_ row: [String: Any]) throws -> CustomCategorySyncContent? {
        var json = row
        json["updated_at"] = "2026-01-01T00:00:00Z"
        let decoded = try JSONDecoder().decode(CustomCategorySyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        return try decoded.opening(with: key).content
    }

    func testMerchantRenamesMergeWithTheAccountsAndGoBackEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        // Here: Pret renamed a minute ago. The account: Amazon renamed, and Pret earlier as "Lunch".
        var here = MerchantRenames()
        here.rename("Pret A Manger", to: "Pret")
        var log = MerchantRenameLog()
        log.record("Pret A Manger", in: here, at: Date().addingTimeInterval(-60))
        here.write(to: h.defaults)
        log.write(to: h.defaults)
        let remote = MerchantRenamesSyncContent(entries: [
            MerchantRenames.key(for: "AMZN Mktp"): .init(name: "Amazon", changedAt: Date().addingTimeInterval(-120)),
            MerchantRenames.key(for: "Pret A Manger"): .init(name: "Lunch", changedAt: Date().addingTimeInterval(-3_600)),
        ])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(MerchantRenamesSyncRow(userID: userID, content: remote).sealing(with: key))) as? [String: Any])
        json["updated_at"] = "2026-12-16T09:00:00Z"
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        // Replaces stubRun's empty reply for the renames row.
        h.http.replaceFirst("/rest/v1/merchant_renames",
                            body: String(data: try JSONSerialization.data(withJSONObject: [json]), encoding: .utf8)!)
        h.http.on("/rest/v1/merchant_renames", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        let names = MerchantRenames.read(from: h.defaults)
        XCTAssertEqual(names.displayName(for: "AMZN Mktp"), "Amazon", "The other device's rename arrived")
        XCTAssertEqual(names.displayName(for: "Pret A Manger"), "Pret", "This device's newer rename is kept")
        let rows = try pushedRows(h, table: "merchant_renames")
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(Set(rows[0].keys), ["user_id", "key_id", "payload"], "No plaintext columns")
        var pushed = rows[0]
        pushed["updated_at"] = "2026-12-16T09:01:00Z"
        let opened = try JSONDecoder().decode(MerchantRenamesSyncRow.self, from: JSONSerialization.data(withJSONObject: pushed))
            .opening(with: key).content
        XCTAssertEqual(opened?.entries[MerchantRenames.key(for: "Pret A Manger")]?.name, "Pret", "The merged names go back")
        XCTAssertEqual(opened?.entries.count, 2)
    }

    func testCategoriesArriveBeforePaymentsAndLocalOnesAreUploadedEncrypted() async throws {
        let h = makeHarness(canWrite: true)
        CustomCategories.replace(with: [gym])
        // Another device made Pets and put a payment in it.
        var vet = transaction("a:vet")
        vet.category = pets.category
        vet.userCategory = pets.category
        stubRun(h, transactions: "[\(try encryptedRowJSON(vet, updatedAt: far(-30)))]",
                categories: "[\(try categoryRowJSON(pets, updatedAt: far(-60)))]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/custom_categories", status: 201, body: "")
        var refreshed = false
        h.service.onDataChanged = { refreshed = true }

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertNotNil(h.service.lastSync)
        XCTAssertEqual(CustomCategories.all, [gym, pets], "The other device's category arrived")
        XCTAssertTrue(refreshed)
        XCTAssertEqual(h.transactions.allStored().first?.categoryRaw, "custom-pets", "Its payment stays in it, not Other")
        let rows = try pushedRows(h, table: "custom_categories")
        XCTAssertEqual(rows.map { $0["id"] as? String }, ["custom-gym"], "Only the category the account lacks is uploaded")
        XCTAssertEqual(Set(rows[0].keys), ["user_id", "id", "key_id", "payload", "deleted_at"], "No plaintext columns")
        XCTAssertFalse(String(describing: rows[0]["payload"]).contains("Gym"))
        XCTAssertEqual(try decryptCategory(rows[0]), CustomCategorySyncContent(name: "Gym", symbolName: "dumbbell", colorHex: 0x0090FF))
        XCTAssertTrue(CustomCategories.syncState.dirty(in: CustomCategories.all).isEmpty, "Both now match the account")
        XCTAssertEqual(CustomCategories.decode(h.defaults.data(forKey: CustomCategories.storageKey)), [gym, pets], "Kept for next launch")

        // The next sync has nothing to send.
        stubRun(h)
        await h.service.sync()
        XCTAssertEqual(try pushedRows(h, table: "custom_categories").count, 1)
    }

    func testRenamesAndDeletionsFromAnotherDeviceArriveHere() async throws {
        let h = makeHarness(canWrite: true)
        CustomCategories.replace(with: [pets, gym])
        CustomCategories.updateSyncState { $0.markSynced(["custom-pets", "custom-gym"], at: Date().addingTimeInterval(1)) }
        var dog = pets
        dog.name = "Dog"
        stubRun(h, categories: "[\(try categoryRowJSON(dog, updatedAt: far(-60))),\(try categoryRowJSON(gym, updatedAt: far(-50), deletedAt: Date()))]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertEqual(CustomCategories.all, [dog], "Renamed and deleted as on the other device")
        XCTAssertEqual(pets.category.displayName, "Dog")
        XCTAssertEqual(SpendCategory(rawValue: "custom-gym"), .other, "The deleted category's payments read as Other")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod != "GET" && $0.url?.path == "/rest/v1/custom_categories" },
                       "Nothing is sent back")
    }

    func testANewerLocalRenameSurvivesAnOlderRemoteVersion() async throws {
        let h = makeHarness(canWrite: true)
        CustomCategories.replace(with: [pets])
        var cat = pets
        cat.name = "Cat"
        stubRun(h, categories: "[\(try categoryRowJSON(cat, updatedAt: far(-3600)))]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/custom_categories", status: 201, body: "")

        await h.service.sync()

        XCTAssertEqual(CustomCategories.all.map(\.name), ["Pets"])
        XCTAssertEqual(try pushedRows(h, table: "custom_categories").map { $0["id"] as? String }, ["custom-pets"], "This device's version is sent")
    }

    func testDeletingACategoryIsSoftWithSubscriptionAndHardWithout() async throws {
        for canWrite in [true, false] {
            let h = makeHarness(canWrite: canWrite)
            CustomCategories.replace(with: [pets])
            CustomCategories.updateSyncState { $0.markSynced(["custom-pets"], at: Date().addingTimeInterval(1)) }
            CustomCategories.replace(with: [])
            XCTAssertEqual(Array(CustomCategories.syncState.deletions.keys), ["custom-pets"])
            // The account still has it: the pulled copy must not bring it back.
            stubRun(h, categories: "[\(try categoryRowJSON(pets, updatedAt: far(-60)))]")
            h.http.on("/rest/v1/user_settings", status: 201, body: "")
            h.http.on("/rest/v1/custom_categories", status: canWrite ? 201 : 204, body: "")

            await h.service.sync()

            XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
            XCTAssertTrue(CustomCategories.all.isEmpty, "The deleted category stays deleted")
            XCTAssertTrue(CustomCategories.syncState.deletions.isEmpty, "The deletion reached the account")
            if canWrite {
                let rows = try pushedRows(h, table: "custom_categories")
                XCTAssertEqual(rows.map { $0["id"] as? String }, ["custom-pets"])
                XCTAssertNotNil(rows[0]["deleted_at"] as? String, "Soft delete, so other devices learn about it")
                XCTAssertEqual(try decryptCategory(rows[0])?.name, "", "The tombstone keeps nothing of the category")
            } else {
                let delete = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "DELETE" })
                XCTAssertEqual(delete.url?.path, "/rest/v1/custom_categories")
                XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" }, "Lapsed users can't upsert")
            }
        }
    }

    func testAMissingCategoriesTableDoesNotStopTheRestSyncing() async throws {
        let h = makeHarness(canWrite: true)
        try h.transactions.apply([transaction("a:local")], refreshedAccountIDs: [])
        CustomCategories.replace(with: [pets])
        // The backend without the categories migration: PostgREST answers 404 for the table.
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/custom_categories", status: 404, body: #"{"code":"PGRST205","message":"Could not find the table"}"#)
        h.http.on("/rest/v1/transactions", body: "[]")
        h.http.on("/rest/v1/visits", body: "[]")
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/savings_goals", body: "[]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")

        await h.service.sync()

        XCTAssertEqual(try pushedRows(h, table: "transactions").count, 1, "Transactions still synced")
        XCTAssertTrue(h.transactions.cloudDirty().isEmpty)
        XCTAssertNotNil(h.service.error, "The failure is still reported")
        XCTAssertEqual(CustomCategories.all, [pets], "Nothing changed here")
        XCTAssertEqual(CustomCategories.syncState.dirty(in: CustomCategories.all).map(\.id), ["custom-pets"], "It waits for the table")
    }

    func testPaymentsWaitWhileTheCategoriesCantBeRead() async throws {
        let h = makeHarness(canWrite: true)
        // Another device put a payment in a category this device hasn't received yet.
        var vet = transaction("a:vet")
        vet.category = pets.category
        vet.userCategory = pets.category
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/custom_categories", status: 503, body: "")
        h.http.on("/rest/v1/transactions", body: "[\(try encryptedRowJSON(vet, updatedAt: far(-30)))]")

        await h.service.sync()

        XCTAssertNotNil(h.service.error)
        XCTAssertTrue(h.transactions.allStored().isEmpty, "Not stored as Other: pulled once the categories are")
        XCTAssertFalse(h.http.requests.contains { $0.url?.path == "/rest/v1/transactions" })
    }

    func testAnotherAccountsCategoriesAreNeverUploaded() async throws {
        let h = makeHarness(canWrite: true)
        CustomCategories.replace(with: [pets])
        // "Delete all data" (or another account signing in) emptied the stored preferences, but
        // the list is still in memory until the app restarts.
        h.defaults.removeObject(forKey: CustomCategories.storageKey)
        h.defaults.removeObject(forKey: CustomCategorySyncState.storageKey)
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")

        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        XCTAssertTrue(CustomCategories.all.isEmpty, "The stored (empty) list is used")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "POST" && $0.url?.path == "/rest/v1/custom_categories" })
    }

    func testGoalRepositoryKeepsGoalsAndOnlyMarksRealChanges() throws {
        let h = makeHarness(canWrite: true)
        try h.goals.save(holiday, now: Date(timeIntervalSince1970: 1_000))
        h.goals.markCloudSynced(ids: ["g1"], at: Date(timeIntervalSince1970: 2_000))

        try h.goals.save(holiday, now: Date(timeIntervalSince1970: 3_000))
        XCTAssertTrue(h.goals.cloudDirty().isEmpty, "Saving a goal unchanged is not a change")

        try h.goals.deleteAll()
        XCTAssertTrue(h.goals.goals().isEmpty)
        XCTAssertTrue(h.service.pendingGoalDeletions().isEmpty, "Erasing this device's data deletes nothing from the account")
        try h.goals.delete(id: "missing")
        XCTAssertTrue(h.service.pendingGoalDeletions().isEmpty)
    }

    // MARK: Recovery key

    private func recoveryJSON(_ recovery: RecoveryKey, for syncKey: SyncKey) throws -> String {
        let wrapped = try SyncKeyRecovery.wrap(syncKey, with: recovery, userID: userID)
        return #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(syncKey.id)","wrapped_key":"\#(wrapped)"}]"#
    }

    func testANewIPhoneWithoutICloudKeychainRestoresWithTheRecoveryKey() async throws {
        let h = makeHarness(canWrite: false, keyOnDevice: false)
        let recovery = RecoveryKey.generate()
        let remote = try encryptedRowJSON(transaction("a:from-other-phone"), updatedAt: far(5))
        // First sync: the key hasn't arrived, but the account has a recovery copy.
        h.http.on("/rest/v1/user_settings", body: "[]")
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/sync_key_recovery", body: try recoveryJSON(recovery, for: key))

        await h.service.sync()
        XCTAssertEqual(h.service.encryptionStatus, .waitingForKey)
        XCTAssertEqual(h.service.recoveryStatus, .setUp, "Settings offers to enter the recovery key")

        // The user types it (lowercase, with spaces: as people do).
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/sync_key_recovery", body: try recoveryJSON(recovery, for: key))
        stubRun(h, transactions: "[\(remote)]")
        h.http.on("/rest/v1/sync_key_recovery", body: try recoveryJSON(recovery, for: key))
        try await h.service.restore(withRecoveryKey: recovery.formatted.lowercased().replacingOccurrences(of: "-", with: " "))

        XCTAssertEqual(h.service.encryptionStatus, .ready)
        XCTAssertNotNil(try h.keyStore.data(for: SecureStoreKey.syncKey(userID: userID, keyID: key.id)), "The key is kept on this iPhone")
        XCTAssertEqual(h.transactions.allStored().map(\.id), ["a:from-other-phone"], "The synced data is readable again")
    }

    func testAWrongOrMistypedRecoveryKeyChangesNothing() async throws {
        let h = makeHarness(canWrite: false, keyOnDevice: false)
        h.http.on("/rest/v1/sync_keys", body: #"[{"user_id":"\#(userID.uuidString.lowercased())","key_id":"\#(key.id)"}]"#)
        h.http.on("/rest/v1/sync_key_recovery", body: try recoveryJSON(RecoveryKey.generate(), for: key))

        do {
            try await h.service.restore(withRecoveryKey: RecoveryKey.generate().formatted)
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? SyncKeyRecoveryError, .wrongRecoveryKey)
        }
        do {
            try await h.service.restore(withRecoveryKey: "ABCDE")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error as? RecoveryKey.ParseError, .wrongLength)
        }
        XCTAssertNil(try h.keyStore.data(for: SecureStoreKey.syncKey(userID: userID, keyID: key.id)))
    }

    func testSavingARecoveryKeyUploadsOnlyTheWrappedKey() async throws {
        let h = makeHarness(canWrite: true)
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/sync_key_recovery", body: "[]")
        await h.service.sync()
        XCTAssertEqual(h.service.recoveryStatus, .notSetUp)

        let recovery = h.service.newRecoveryKey()
        XCTAssertFalse(h.http.requests.contains { $0.url?.path == "/rest/v1/sync_key_recovery" && $0.httpMethod == "POST" },
                       "Nothing is stored before the user confirms they kept it")
        h.http.on("/rest/v1/sync_key_recovery", status: 201, body: "")
        try await h.service.saveRecoveryKey(recovery)

        XCTAssertEqual(h.service.recoveryStatus, .setUp)
        let post = try XCTUnwrap(h.http.requests.last { $0.url?.path == "/rest/v1/sync_key_recovery" && $0.httpMethod == "POST" })
        let body = String(decoding: try XCTUnwrap(post.httpBody), as: UTF8.self)
        XCTAssertFalse(body.contains(key.data.base64EncodedString()))
        XCTAssertFalse(body.contains(recovery.formatted))
    }

    // MARK: Retention

    private func wireRetention(_ h: Harness) -> RetentionService {
        let retention = RetentionService(settings: h.settings, transactions: h.transactions, visits: h.visits)
        let service = h.service
        retention.onPruned = { service.queuePurge(transactionIDs: $0, visitIDs: $1) }
        service.applyRetention = { retention.apply() }
        return retention
    }

    func testExpiredHistoryIsHardDeletedFromTheAccount() async throws {
        let h = makeHarness(canWrite: true)
        let retention = wireRetention(h)
        let old = Date().addingTimeInterval(-200 * 86_400)
        try h.transactions.apply([transaction("a:old", at: old), transaction("a:new")], refreshedAccountIDs: [])
        h.settings.dataRetention = .ninetyDays

        XCTAssertTrue(retention.apply())
        stubRun(h)
        h.http.on("/rest/v1/user_settings", status: 201, body: "")
        h.http.on("/rest/v1/transactions", status: 204, body: "")
        h.http.on("/rest/v1/transactions", status: 201, body: "")
        await h.service.sync()

        XCTAssertNil(h.service.error, "\(String(describing: h.service.error))")
        let delete = try XCTUnwrap(h.http.requests.first { $0.httpMethod == "DELETE" && $0.url?.path == "/rest/v1/transactions" })
        XCTAssertEqual(delete.url?.query?.removingPercentEncoding?.contains(#"id=in.("a:old")"#), true, "Hard-deleted by id: no tombstone keeps it")
        let pushed = try pushedRows(h, table: "transactions")
        XCTAssertEqual(pushed.compactMap { $0["id"] as? String }, ["a:new"], "The expired row is never uploaded again")
        XCTAssertTrue(h.transactions.pendingDeletions().isEmpty, "No tombstone was recorded")
    }

    func testRowsPulledPastTheRetentionPeriodAreDroppedAndPurged() async throws {
        let h = makeHarness(canWrite: false)
        _ = wireRetention(h)
        h.settings.dataRetention = .oneYear
        let ancient = try encryptedRowJSON(transaction("a:ancient", at: Date().addingTimeInterval(-500 * 86_400)), updatedAt: far(1))
        let recent = try encryptedRowJSON(transaction("a:recent"), updatedAt: far(2))
        stubRun(h, transactions: "[\(ancient),\(recent)]")
        h.http.on("/rest/v1/transactions", status: 204, body: "")

        await h.service.sync()

        XCTAssertEqual(h.transactions.allStored().map(\.id), ["a:recent"])
        XCTAssertTrue(h.http.requests.contains { $0.httpMethod == "DELETE" && $0.url?.query?.contains("ancient") == true },
                      "Another device's expired row is deleted from the account, even without a subscription")
    }

    func testANewerLongerPeriodFromAnotherDeviceWinsBeforeAnythingIsDeleted() async throws {
        let h = makeHarness(canWrite: false)
        let retention = wireRetention(h)
        let service = h.service
        retention.isManagedByCloudSync = { service.syncsAccount }
        try h.transactions.apply([transaction("a:old", at: Date().addingTimeInterval(-200 * 86_400))], refreshedAccountIDs: [])
        // This device last knew 90 days; another device has since chosen Forever.
        h.settings.applyRemote(SyncedSettings(locationLogging: false, calendarWriting: false, onlyNamedPlaces: true, minimumVisitMinutes: 5,
                                              aiAssistant: false, retentionDays: 90))
        h.defaults.set(Date(timeIntervalSince1970: 0), forKey: "cloud.settingsPushedAt.\(userID.uuidString)")

        XCTAssertFalse(retention.applyUnlessManagedByCloudSync(), "The pipeline waits for the account's settings")
        XCTAssertEqual(h.transactions.allStored().count, 1)

        let forever = #"[{"user_id":"\#(userID.uuidString.lowercased())","settings":{"locationLogging":false,"calendarWriting":false,"onlyNamedPlaces":true,"minimumVisitMinutes":5,"aiAssistant":false},"updated_at":"\#(far(60))"}]"#
        stubRun(h, settings: forever)
        await h.service.sync()

        XCTAssertEqual(h.settings.dataRetention, .forever)
        XCTAssertEqual(h.transactions.allStored().map(\.id), ["a:old"], "Nothing deleted under the stale period")
        XCTAssertFalse(h.http.requests.contains { $0.httpMethod == "DELETE" })
    }

    func testDeletionsMadeWhileSignedOutReachTheAccountLater() async throws {
        let h = makeHarness(canWrite: false)
        stubRun(h)
        await h.service.sync()
        // Signed out: the local data still belongs to that account.
        h.service.currentUserID = { nil }
        XCTAssertFalse(h.service.syncsAccount, "Signed out: the pipeline prunes by itself")
        h.service.queuePurge(transactionIDs: ["a:expired"], visitIDs: [])

        let userID = self.userID
        h.service.currentUserID = { userID }
        stubRun(h)
        h.http.on("/rest/v1/transactions", status: 204, body: "")
        await h.service.sync()

        XCTAssertTrue(h.http.requests.contains { $0.httpMethod == "DELETE" && $0.url?.query?.removingPercentEncoding?.contains("a:expired") == true })
    }

    func testOtherDevicesSettingsWithoutRetentionKeepEverything() throws {
        let h = makeHarness(canWrite: false)
        h.settings.dataRetention = .ninetyDays
        // Written by an app version before retention existed.
        let older = try JSONDecoder().decode(SyncedSettings.self, from: Data(#"{"locationLogging":false,"calendarWriting":false,"onlyNamedPlaces":true,"minimumVisitMinutes":5,"aiAssistant":false}"#.utf8))
        h.settings.applyRemote(older)
        XCTAssertEqual(h.settings.dataRetention, .forever)
        h.settings.applyRemote(SyncedSettings(locationLogging: false, calendarWriting: false, onlyNamedPlaces: true, minimumVisitMinutes: 5,
                                              aiAssistant: false, retentionDays: 365))
        XCTAssertEqual(h.settings.dataRetention, .oneYear)
        XCTAssertEqual(h.settings.synced.retentionDays, 365, "Synced to the account")
    }
}

@MainActor
final class RetentionTests: XCTestCase {
    func testPeriods() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(DataRetention.forever.cutoff(now: now), "Forever deletes nothing")
        let cutoff = try? XCTUnwrap(DataRetention.ninetyDays.cutoff(now: now))
        // 90 calendar days before the start of today (a clock change can add or remove an hour).
        XCTAssertEqual(cutoff.map { now.timeIntervalSince($0) / 86_400 }.map { $0 > 89.9 && $0 < 91.1 }, true)
        XCTAssertEqual(DataRetention(days: nil), .forever)
        XCTAssertEqual(DataRetention(days: 365), .oneYear)
        XCTAssertEqual(DataRetention(days: 200), .oneYear, "An unknown period keeps more, never less")
        XCTAssertEqual(DataRetention(days: 5_000), .forever)
    }

    func testOldHistoryIsDeletedHereWithoutTombstones() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let transactions = TransactionRepository(container: container)
        let visits = VisitRepository(container: container)
        let settings = AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let retention = RetentionService(settings: settings, transactions: transactions, visits: visits)
        var tombstoned: [BankTransaction] = []
        transactions.onDeleted = { tombstoned += $0 }
        var pruned: (Set<String>, Set<String>)?
        retention.onPruned = { pruned = ($0, $1) }

        let now = Date()
        let old = now.addingTimeInterval(-120 * 86_400)
        func tx(_ id: String, _ date: Date) -> BankTransaction {
            BankTransaction(id: id, accountID: "a", merchant: "Pret", rawDescription: "PRET", amountMinor: 450, direction: .debit,
                            bankCategory: "PURCHASE", category: .eatingOut, timestamp: date, hasTime: true, isPending: false)
        }
        try transactions.apply([tx("old", old), tx("new", now)], refreshedAccountIDs: [])
        transactions.addPendingDeletions([tx("old-deleted", old), tx("new-deleted", now)])
        let oldVisit = try XCTUnwrap(visits.record(VisitEvent(arrival: old, departure: old.addingTimeInterval(1_800), latitude: 51.5, longitude: -0.1, horizontalAccuracy: 20)))
        _ = try XCTUnwrap(visits.record(VisitEvent(arrival: now.addingTimeInterval(-3_600), departure: now.addingTimeInterval(-1_800), latitude: 51.5, longitude: -0.1, horizontalAccuracy: 20)))

        XCTAssertFalse(retention.apply(now: now), "Forever: nothing happens")
        XCTAssertEqual(transactions.allStored().count, 2)

        settings.dataRetention = .ninetyDays
        XCTAssertEqual(retention.count(for: .ninetyDays, now: now).transactions, 1, "Shown before the user confirms")
        XCTAssertEqual(retention.count(for: .ninetyDays, now: now).visits, 1)
        XCTAssertTrue(retention.apply(now: now))

        XCTAssertEqual(transactions.allStored().map(\.id), ["new"])
        XCTAssertEqual(visits.allVisits().count, 1)
        XCTAssertFalse(visits.allVisits().contains { $0.id == oldVisit.id })
        XCTAssertTrue(tombstoned.isEmpty, "Expired rows aren't tombstoned (a tombstone keeps the content in the account)")
        XCTAssertEqual(transactions.pendingDeletions().map(\.transaction.id), ["new-deleted"], "An expired deletion becomes a purge")
        XCTAssertEqual(pruned?.0, ["old", "old-deleted"])
        XCTAssertEqual(pruned?.1, [oldVisit.id])
    }
}

/// Review fixes: pulled rows must not undo local deletions or import another device's calendar state.
@MainActor
final class CloudApplyRemoteTests: XCTestCase {
    private let userID = UUID()

    func testPulledRowDoesNotResurrectAPendingLocalDeletion() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        let deleted = BankTransaction(id: "a:pending", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 1_287,
                                      direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: Date(),
                                      hasTime: true, isPending: true)
        let key = SyncKey.generate()
        let oldCopy = try TransactionSyncRow(stored: deleted, userID: userID).sealing(with: key).opening(with: key)

        let changed = try repository.applyRemote([oldCopy], pendingDeletionIDs: ["a:pending"])

        XCTAssertFalse(changed)
        XCTAssertTrue(repository.allStored().isEmpty)
    }

    func testPulledVisitKeepsCalendarStateLocal() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = VisitRepository(container: container)
        // A legacy row still carries another device's calendar columns; they must not be imported.
        let json = #"{"user_id":"\#(userID.uuidString.lowercased())","id":"v1","arrival":"2026-11-18T08:00:00Z","departure":null,"latitude":51.5,"longitude":-0.12,"place_name":"Costa Coffee","place_category":"cafe","is_named_place":true,"is_resolved":true,"calendar_event_id":"dlvother","calendar_content_hash":"hash-from-other-device","calendar_synced_at":"2026-11-18T09:00:00Z","updated_at":"2026-11-18T09:00:00Z","deleted_at":null}"#
        let row = try JSONDecoder().decode(VisitSyncRow.self, from: Data(json.utf8))

        try repository.applyRemote([row])

        let stored = try XCTUnwrap(repository.allVisits().first)
        XCTAssertEqual(stored.placeName, "Costa Coffee")
        XCTAssertNil(stored.calendarEventID)
        XCTAssertNil(stored.calendarContentHash)
        XCTAssertNil(stored.calendarSyncedAt)
        XCTAssertNil(stored.cloudSyncedAt, "A plaintext row stays dirty, to be re-uploaded encrypted")
    }

    func testDecryptedRowsAreMarkedSynced() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = TransactionRepository(container: container)
        let key = SyncKey.generate()
        let transaction = BankTransaction(id: "a:1", accountID: "a", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 1_287,
                                          direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: Date(),
                                          hasTime: true, isPending: false)
        let row = try TransactionSyncRow(stored: transaction, userID: userID).sealing(with: key).opening(with: key)

        XCTAssertTrue(try repository.applyRemote([row]))

        XCTAssertNotNil(repository.allStored().first?.cloudSyncedAt)
        XCTAssertTrue(repository.cloudDirty().isEmpty, "Already in the account, encrypted: nothing to push back")
    }
}
