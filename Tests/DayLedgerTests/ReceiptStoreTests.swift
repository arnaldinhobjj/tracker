import UIKit
import XCTest
@testable import DayLedger

/// Receipt photos: saved small, found again by payment, left out of backups, and removed with
/// their payment or all at once.
@MainActor
final class ReceiptStoreTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("ReceiptStoreTests-\(UUID().uuidString)", isDirectory: true)

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func photo(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func testAReceiptIsSavedScaledDownAndFoundByItsPayment() throws {
        let store = ReceiptStore(directory: directory)
        XCTAssertFalse(store.hasReceipt(for: "tx/1+a"))

        try store.save(photo(width: 4_000, height: 3_000), for: "tx/1+a")

        XCTAssertTrue(store.hasReceipt(for: "tx/1+a"))
        XCTAssertFalse(store.hasReceipt(for: "tx-2"))
        XCTAssertEqual(store.transactionIDs, ["tx/1+a"])
        let saved = try XCTUnwrap(store.image(for: "tx/1+a"))
        XCTAssertEqual(max(saved.size.width * saved.scale, saved.size.height * saved.scale), ReceiptStore.maxPixelSize)
    }

    func testTheFolderIsLeftOutOfBackups() throws {
        let store = ReceiptStore(directory: directory)
        try store.save(photo(width: 10, height: 10), for: "tx-1")
        let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        XCTAssertEqual(values.isExcludedFromBackup, true)
    }

    func testReceiptsOfPaymentsThatAreGoneAreRemoved() throws {
        let store = ReceiptStore(directory: directory)
        try store.save(photo(width: 10, height: 10), for: "kept")
        try store.save(photo(width: 10, height: 10), for: "gone")

        store.removeOrphans { $0 == "kept" }

        XCTAssertEqual(store.transactionIDs, ["kept"])
    }

    func testDeleteAndDeleteAll() throws {
        let store = ReceiptStore(directory: directory)
        try store.save(photo(width: 10, height: 10), for: "a")
        try store.save(photo(width: 10, height: 10), for: "b")

        store.delete(for: "a")
        XCTAssertFalse(store.hasReceipt(for: "a"))
        XCTAssertTrue(store.hasReceipt(for: "b"))

        store.deleteAll()
        XCTAssertTrue(store.transactionIDs.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testFileNamesRoundTripAnyID() {
        for id in ["simple", "with/slash+plus=equals", "é ü 💷", ""] {
            XCTAssertEqual(ReceiptStore.transactionID(fromFileName: ReceiptStore.fileName(for: id)), id)
        }
        XCTAssertNil(ReceiptStore.transactionID(fromFileName: ".DS_Store"))
    }
}
