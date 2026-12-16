import Foundation
import SharedModels
import XCTest

final class BulkSelectionTests: XCTestCase {
    private func tx(_ id: String, _ merchant: String) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: 100,
                        direction: .debit, bankCategory: "PURCHASE", category: .other,
                        timestamp: Date(timeIntervalSince1970: 0), hasTime: true, isPending: false)
    }

    func testTogglePicksAndUnpicks() {
        var selection = BulkSelection()
        selection.toggle("1")
        selection.toggle("2")
        XCTAssertEqual(selection.ids, ["1", "2"])
        selection.toggle("1")
        XCTAssertEqual(selection.ids, ["2"])
        XCTAssertFalse(selection.contains("1"))
        XCTAssertEqual(selection.count, 1)
    }

    func testSelectAllShownAndBackToNone() {
        var selection = BulkSelection(["1"])
        XCTAssertFalse(selection.containsAll(["1", "2", "3"]))
        selection.toggleAll(["1", "2", "3"])
        XCTAssertEqual(selection.ids, ["1", "2", "3"])
        XCTAssertTrue(selection.containsAll(["1", "2", "3"]))
        selection.toggleAll(["1", "2", "3"])
        XCTAssertTrue(selection.isEmpty)
        XCTAssertFalse(selection.containsAll([]), "Nothing shown: nothing to have picked")
    }

    func testPaymentsNoLongerShownAreDropped() {
        var selection = BulkSelection(["1", "2", "3"])
        selection.keepOnly(shown: ["2", "3", "4"])
        XCTAssertEqual(selection.ids, ["2", "3"])
        selection.removeAll()
        XCTAssertTrue(selection.isEmpty)
    }

    func testPickedPaymentsAndTheirMerchantsKeepTheListOrder() {
        let list = [tx("1", "Tesco"), tx("2", "Costa"), tx("3", "Tesco"), tx("4", "Pret")]
        let selection = BulkSelection(["4", "3", "1"])
        XCTAssertEqual(selection.picked(from: list).map(\.id), ["1", "3", "4"])
        XCTAssertEqual(selection.merchants(from: list), ["Tesco", "Pret"])
    }
}
