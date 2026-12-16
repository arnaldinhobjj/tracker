import XCTest
@testable import AccountKit

final class MerchantRenamesSyncRowTests: XCTestCase {
    private let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let key = SyncKey(data: Data(repeating: 7, count: 32))!
    private let content = MerchantRenamesSyncContent(entries: [
        "amzn mktp": .init(name: "Amazon", changedAt: Date(timeIntervalSince1970: 1_800_000_000)),
        "pret manger": .init(name: nil, changedAt: Date(timeIntervalSince1970: 1_800_000_060)),
    ])

    private func keys(_ value: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    func testTheRowUploadsOnlyCiphertext() throws {
        let row = try MerchantRenamesSyncRow(userID: userID, content: content).sealing(with: key)
        let json = try keys(row)
        XCTAssertEqual(MerchantRenamesSyncRow.table, "merchant_renames")
        XCTAssertEqual(Set(json.keys), ["user_id", "key_id", "payload"])
        let text = String(data: try JSONEncoder().encode(row), encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("Amazon") || text.contains("amzn") || text.contains("pret"), "No merchant leaves the device readable")
        XCTAssertThrowsError(try JSONEncoder().encode(MerchantRenamesSyncRow(userID: userID, content: content)), "Never unencrypted")
    }

    func testTheRowRoundTripsAndOpensOnlyForItsUserAndKey() throws {
        var json = try keys(MerchantRenamesSyncRow(userID: userID, content: content).sealing(with: key))
        json["updated_at"] = "2026-12-16T09:00:00.123456+00:00"
        let pulled = try JSONDecoder().decode(MerchantRenamesSyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(pulled.content)
        XCTAssertEqual(try pulled.opening(with: key).content, content)

        var other = pulled
        other.userID = UUID()
        XCTAssertThrowsError(try other.opening(with: key), "Bound to its user")
        XCTAssertThrowsError(try pulled.opening(with: SyncKey(data: Data(repeating: 9, count: 32))!))
    }
}
