import XCTest
@testable import AccountKit

final class CustomCategorySyncRowTests: XCTestCase {
    private let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let key = SyncKey(data: Data(repeating: 7, count: 32))!
    private let id = "custom-0b4c6a1e-8d1f-4a55-9a3e-2f9c1d7b6e10"
    private let content = CustomCategorySyncContent(name: "Pets", symbolName: "pawprint", colorHex: 0x30A46C)

    private func keys(_ value: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    func testCategoryRowUploadsOnlyCiphertext() throws {
        let row = try CustomCategorySyncRow(userID: userID, id: id, content: content).sealing(with: key)
        let json = try keys(row)
        XCTAssertEqual(CustomCategorySyncRow.table, "custom_categories")
        XCTAssertEqual(Set(json.keys), ["user_id", "id", "key_id", "payload", "deleted_at"])
        XCTAssertTrue(json["deleted_at"] is NSNull, "Every column is always written")
        XCTAssertEqual(json["id"] as? String, id)
        XCTAssertEqual(json["key_id"] as? String, key.id)
        let text = String(data: try JSONEncoder().encode(row), encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("Pets") || text.contains("pawprint"), "No plaintext leaves the device")
    }

    func testUnsealedCategoryRowsCannotBeEncoded() {
        XCTAssertThrowsError(try JSONEncoder().encode(CustomCategorySyncRow(userID: userID, id: id, content: content)))
        XCTAssertThrowsError(try CustomCategorySyncRow(userID: userID, id: id, content: nil).sealing(with: key))
    }

    func testCategoryRowRoundTripsThroughTheServerEncrypted() throws {
        let deletedAt = Date(timeIntervalSince1970: 1_700_000_000)
        var json = try keys(CustomCategorySyncRow(userID: userID, id: id, content: content, deletedAt: deletedAt).sealing(with: key))
        json["updated_at"] = "2026-12-12T09:00:00.123456+00:00"
        let pulled = try JSONDecoder().decode(CustomCategorySyncRow.self, from: JSONSerialization.data(withJSONObject: json))

        XCTAssertNil(pulled.content, "Encrypted until opened")
        XCTAssertEqual(pulled.cursorID, id)
        XCTAssertEqual(pulled.deletedAt, deletedAt)
        XCTAssertEqual(try pulled.opening(with: key).content, content)
    }

    func testACategoryRowOpensOnlyAsItselfWithItsKey() throws {
        let row = try CustomCategorySyncRow(userID: userID, id: id, content: content).sealing(with: key)
        var moved = row
        moved.id = "custom-other"
        XCTAssertThrowsError(try moved.opening(with: key), "The payload is bound to its row")
        XCTAssertThrowsError(try row.opening(with: SyncKey(data: Data(repeating: 9, count: 32))!))
    }
}
