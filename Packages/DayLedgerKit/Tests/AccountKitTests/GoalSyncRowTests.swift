import XCTest
@testable import AccountKit

final class GoalSyncRowTests: XCTestCase {
    private let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let key = SyncKey(data: Data(repeating: 7, count: 32))!
    private let content = GoalSyncContent(name: "Holiday", targetMinor: 120_000, savedMinor: 30_000,
                                          targetDate: Date(timeIntervalSince1970: 1_800_000_000))

    private func keys(_ value: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    func testGoalRowUploadsOnlyCiphertext() throws {
        let row = try GoalSyncRow(userID: userID, id: "g1", content: content).sealing(with: key)
        let json = try keys(row)
        XCTAssertEqual(GoalSyncRow.table, "savings_goals")
        XCTAssertEqual(Set(json.keys), ["user_id", "id", "key_id", "payload", "deleted_at"])
        XCTAssertNil(json["updated_at"], "updated_at belongs to the server trigger")
        XCTAssertTrue(json["deleted_at"] is NSNull, "Every column is always written")
        XCTAssertEqual(json["user_id"] as? String, userID.uuidString.lowercased())
        XCTAssertEqual(json["id"] as? String, "g1")
        XCTAssertEqual(json["key_id"] as? String, key.id)
        XCTAssertTrue(try XCTUnwrap(json["payload"] as? String).hasPrefix("v1."))
        let text = String(data: try JSONEncoder().encode(row), encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("Holiday") || text.contains("targetMinor"), "No plaintext leaves the device")
    }

    func testUnsealedGoalRowsCannotBeEncoded() {
        XCTAssertThrowsError(try JSONEncoder().encode(GoalSyncRow(userID: userID, id: "g1", content: content)))
        XCTAssertThrowsError(try GoalSyncRow(userID: userID, id: "g1", content: nil).sealing(with: key))
    }

    func testGoalRowRoundTripsThroughTheServerEncrypted() throws {
        var json = try keys(GoalSyncRow(userID: userID, id: "g1", content: content).sealing(with: key))
        // What the server sends back.
        json["updated_at"] = "2026-12-11T09:00:00.123456+00:00"
        let pulled = try JSONDecoder().decode(GoalSyncRow.self, from: JSONSerialization.data(withJSONObject: json))

        XCTAssertNil(pulled.content, "Encrypted until opened")
        XCTAssertEqual(pulled.updatedAt, "2026-12-11T09:00:00.123456+00:00")
        XCTAssertEqual(pulled.cursorID, "g1")
        XCTAssertEqual(try pulled.opening(with: key).content, content)
    }

    func testAGoalWithoutATargetDateRoundTrips() throws {
        let open = GoalSyncContent(name: "Rainy day", targetMinor: 50_000, savedMinor: 0, targetDate: nil)
        let row = try GoalSyncRow(userID: userID, id: "g2", content: open).sealing(with: key)
        XCTAssertEqual(try row.opening(with: key).content, open)
    }

    func testAGoalRowOpensOnlyAsItselfWithItsKey() throws {
        let row = try GoalSyncRow(userID: userID, id: "g1", content: content).sealing(with: key)
        var moved = row
        moved.id = "g2"
        moved.content = nil
        XCTAssertThrowsError(try moved.opening(with: key), "The payload is bound to its row")
        let other = SyncKey(data: Data(repeating: 9, count: 32))!
        XCTAssertThrowsError(try row.opening(with: other))
    }

    func testADeletedGoalKeepsItsDeletionDate() throws {
        let deletedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let json = try keys(GoalSyncRow(userID: userID, id: "g1", content: content, deletedAt: deletedAt).sealing(with: key))
        let pulled = try JSONDecoder().decode(GoalSyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(pulled.deletedAt, deletedAt)
    }
}
