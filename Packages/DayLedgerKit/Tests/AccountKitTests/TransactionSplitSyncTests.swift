import XCTest
@testable import AccountKit

/// A split payment's parts travel end-to-end encrypted inside the transaction's row, and versions
/// before splits ignore them.
final class TransactionSplitSyncTests: XCTestCase {
    private let userID = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
    private let key = SyncKey(data: Data(repeating: 7, count: 32))!

    private func content(split: TransactionSplitSyncContent?) -> TransactionSyncContent {
        TransactionSyncContent(accountID: "acc", merchant: "Tesco", rawDescription: "TESCO STORES", amountMinor: 3_000, currency: "GBP",
                               direction: "debit", bankCategory: "PURCHASE", category: "groceries",
                               occurredAt: Date(timeIntervalSince1970: 0), hasTime: true, isPending: false, split: split)
    }

    private let split = TransactionSplitSyncContent(parts: [.init(amountMinor: 2_000, category: "groceries"),
                                                            .init(amountMinor: 1_000, category: "custom-abc")])

    /// Sealed, sent to the server, pulled back and opened.
    private func roundTrip(_ content: TransactionSyncContent) throws -> TransactionSyncContent? {
        let sealed = try TransactionSyncRow(userID: userID, id: "acc:tx1", content: content).sealing(with: key)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sealed)) as? [String: Any])
        json["updated_at"] = "2026-12-15T09:00:00.123456+00:00"
        let pulled = try JSONDecoder().decode(TransactionSyncRow.self, from: JSONSerialization.data(withJSONObject: json))
        return try pulled.opening(with: key).content
    }

    func testThePartsRoundTripEncrypted() throws {
        let sealed = try TransactionSyncRow(userID: userID, id: "acc:tx1", content: content(split: split)).sealing(with: key)
        let text = String(data: try JSONEncoder().encode(sealed), encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("split") || text.contains("custom-abc"), "Only inside the sealed payload")

        XCTAssertEqual(try roundTrip(content(split: split))?.split, split)
    }

    func testARemovedSplitsNoteRoundTrips() throws {
        let removed = TransactionSplitSyncContent(parts: [], removedFromAmountMinor: 2_500)
        XCTAssertEqual(try roundTrip(content(split: removed))?.split, removed)
    }

    func testAPaymentThatIsntSplitHasNoSplitKey() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(content(split: nil))) as? [String: Any])
        XCTAssertNil(json["split"], "Rows look exactly as they did before splits")
        XCTAssertNil(try roundTrip(content(split: nil))?.split)
    }

    func testOlderVersionsIgnoreTheParts() throws {
        // What a version before splits decodes the sealed content as: the same type without `split`.
        struct OlderContent: Decodable {
            var accountID: String
            var merchant: String
            var amountMinor: Int
            var category: String
            var occurredAt: Date
        }
        let data = try JSONEncoder().encode(content(split: split))
        let older = try JSONDecoder().decode(OlderContent.self, from: data)
        XCTAssertEqual(older.merchant, "Tesco")
        XCTAssertEqual(older.amountMinor, 3_000, "The whole payment")
    }

    func testContentFromBeforeSplitsReadsAsNotSplit() throws {
        // Sealed content written by an earlier version: no `split` key at all.
        let earlier = #"{"accountID":"acc","merchant":"Tesco","rawDescription":"TESCO","amountMinor":3000,"currency":"GBP","direction":"debit","bankCategory":"PURCHASE","category":"groceries","occurredAt":0,"hasTime":true,"isPending":false}"#
        let decoded = try JSONDecoder().decode(TransactionSyncContent.self, from: Data(earlier.utf8))
        XCTAssertNil(decoded.split)
    }

    func testAPartLeftOutOfSpendingKeepsItsFlagEncrypted() throws {
        let receipt = TransactionSplitSyncContent(parts: [.init(amountMinor: 1_000, category: "eatingOut"),
                                                          .init(amountMinor: 2_000, category: "eatingOut", excludedFromSpending: true)])
        let pulled = try roundTrip(content(split: receipt))
        XCTAssertEqual(pulled?.split?.parts.map(\.excludedFromSpending), [nil, true])
    }
}
