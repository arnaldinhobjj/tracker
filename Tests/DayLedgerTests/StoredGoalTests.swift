import AccountKit
import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

/// Savings goals are kept on the device and travel to the account encrypted.
@MainActor
final class StoredGoalTests: XCTestCase {
    private let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let key = SyncKey(data: Data(repeating: 7, count: 32))!
    private let goal = SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000,
                                   targetDate: Date(timeIntervalSince1970: 1_800_000_000))

    func testAGoalIsStoredAndReadBackUnchanged() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let context = ModelContext(container)
        context.insert(StoredGoal(goal))
        context.insert(StoredGoal(SavingsGoal(id: "g2", name: "Rainy day", targetMinor: 50_000)))
        try context.save()

        let stored = try ModelContext(container).fetch(FetchDescriptor<StoredGoal>(sortBy: [SortDescriptor(\.id)]))

        XCTAssertEqual(stored.map(\.domain), [goal, SavingsGoal(id: "g2", name: "Rainy day", targetMinor: 50_000)])
        XCTAssertNil(stored[1].targetDate, "The target date is optional")
        XCTAssertTrue(stored.allSatisfy(\.needsCloudPush), "A new goal still has to reach the cloud")
        XCTAssertTrue(stored.allSatisfy { $0.cloudSyncedAt == nil })
    }

    func testChangingAGoalMarksItForUpload() {
        let stored = StoredGoal(goal, updatedAt: Date(timeIntervalSince1970: 1_000))
        stored.needsCloudPush = false
        var changed = goal
        changed.savedMinor = 45_000
        changed.targetDate = nil

        stored.update(from: changed, at: Date(timeIntervalSince1970: 2_000))

        XCTAssertEqual(stored.domain, changed)
        XCTAssertEqual(stored.updatedAt, Date(timeIntervalSince1970: 2_000))
        XCTAssertTrue(stored.needsCloudPush)
    }

    func testAGoalRoundTripsThroughAnEncryptedRow() throws {
        let sealed = try GoalSyncRow(stored: goal, userID: userID).sealing(with: key)
        let data = try JSONEncoder().encode(sealed)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("Holiday") || text.contains("targetMinor"), "No plaintext leaves the device")

        let pulled = try JSONDecoder().decode(GoalSyncRow.self, from: data)

        XCTAssertNil(pulled.savingsGoal, "Encrypted until opened")
        XCTAssertEqual(try pulled.opening(with: key).savingsGoal, goal)
    }
}
