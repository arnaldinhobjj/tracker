import Foundation
import XCTest
@testable import SharedModels

final class TransactionSplitTests: XCTestCase {
    private func payment(_ amount: Int = 3_000, id: String = "acc:tx1", direction: TransactionDirection = .debit,
                         category: SpendCategory = .groceries) -> BankTransaction {
        BankTransaction(id: id, accountID: "acc", merchant: "Tesco", rawDescription: "TESCO STORES", amountMinor: amount,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: Date(timeIntervalSince1970: 1_765_000_000), hasTime: true, isPending: false,
                        note: "Weekly shop")
    }

    private func split(_ parts: (Int, SpendCategory)...) -> TransactionSplit {
        TransactionSplit(parts: parts.map { TransactionSplit.Part(amountMinor: $0.0, category: $0.1) })
    }

    // MARK: Sums

    func testPartsMustAddUpToThePayment() {
        XCTAssertNil(split((2_000, .groceries), (1_000, .home)).problem(totalMinor: 3_000))
        XCTAssertEqual(split((2_000, .groceries), (500, .home)).problem(totalMinor: 3_000), .under(500))
        XCTAssertEqual(split((2_000, .groceries), (1_200, .home)).problem(totalMinor: 3_000), .over(200))
    }

    func testTwoToFivePartsEachWithSomethingInIt() {
        XCTAssertEqual(split((3_000, .groceries)).problem(totalMinor: 3_000), .tooFewParts)
        XCTAssertEqual(TransactionSplit(parts: Array(repeating: .init(amountMinor: 500, category: .other), count: 6))
            .problem(totalMinor: 3_000), .tooManyParts)
        XCTAssertNil(TransactionSplit(parts: Array(repeating: .init(amountMinor: 600, category: .other), count: 5))
            .problem(totalMinor: 3_000))
        XCTAssertEqual(split((3_000, .groceries), (0, .home)).problem(totalMinor: 3_000), .emptyPart)
        XCTAssertEqual(split((3_100, .groceries), (-100, .home)).problem(totalMinor: 3_000), .emptyPart)
    }

    // MARK: Rounding

    func testEvenPartsGiveTheSparePenniesToTheFirstParts() {
        XCTAssertEqual(TransactionSplit.even(totalMinor: 1_000, count: 3, category: .other).parts.map(\.amountMinor), [334, 333, 333])
        XCTAssertEqual(TransactionSplit.even(totalMinor: 1_001, count: 4, category: .other).parts.map(\.amountMinor), [251, 250, 250, 250])
        XCTAssertEqual(TransactionSplit.even(totalMinor: 999, count: 5, category: .other).parts.map(\.amountMinor), [200, 200, 200, 200, 199])
        XCTAssertEqual(TransactionSplit.even(totalMinor: 2, count: 2, category: .other).parts.map(\.amountMinor), [1, 1])
    }

    func testEvenPartsAlwaysAddUp() {
        for total in [2, 7, 99, 1_000, 12_345, 1_000_003] {
            for count in 2...5 {
                let even = TransactionSplit.even(totalMinor: total, count: count, category: .home)
                XCTAssertEqual(even.totalMinor, total, "\(total) in \(count)")
                XCTAssertEqual(even.parts.count, count)
                XCTAssertTrue(even.parts.allSatisfy { $0.category == .home })
            }
        }
    }

    func testEvenPartsKeepToTwoToFive() {
        XCTAssertEqual(TransactionSplit.even(totalMinor: 900, count: 1, category: .other).parts.count, 2)
        XCTAssertEqual(TransactionSplit.even(totalMinor: 900, count: 9, category: .other).parts.count, 5)
    }

    // MARK: Ids

    func testPartIDsAreThePaymentsIDAndANumber() {
        XCTAssertEqual(TransactionSplit.partID(parentID: "acc:tx1", number: 2), "acc:tx1#2")
        XCTAssertEqual(TransactionSplit.parentID(ofPartID: "acc:tx1#2"), "acc:tx1")
        XCTAssertEqual(TransactionSplit.partNumber(ofPartID: "acc:tx1#5"), 5)
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "acc:tx1"))
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "acc:tx1#6"), "There are at most five parts")
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "acc:tx1#0"))
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "acc:tx1#12"))
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "#1"))
        XCTAssertNil(TransactionSplit.parentID(ofPartID: "manual:6F1C-A"))
    }

    // MARK: Reading

    func testASplitPaymentIsReadAsItsParts() {
        let parts = TransactionSplit.payments(for: payment(), split: split((2_000, .groceries), (1_000, .home)))

        XCTAssertEqual(parts.map(\.id), ["acc:tx1#1", "acc:tx1#2"])
        XCTAssertEqual(parts.map(\.amountMinor), [2_000, 1_000])
        XCTAssertEqual(parts.map(\.category), [.groceries, .home])
        XCTAssertEqual(parts.map(\.userCategory), [.groceries, .home], "Chosen by the user: never sorted again")
        XCTAssertTrue(parts.allSatisfy { $0.merchant == "Tesco" && $0.note == "Weekly shop" && $0.direction == .debit })
        XCTAssertEqual(parts.map(\.timestamp), [payment().timestamp, payment().timestamp])
    }

    func testTotalsCountThePartsInTheirOwnCategories() {
        let parts = TransactionSplit.payments(for: payment(), split: split((2_000, .groceries), (1_000, .home)))
        let byCategory = SpendingInsights.byCategory(parts)

        XCTAssertEqual(SpendingCalculator.netSpendMinor(parts), 3_000, "The same total as the payment")
        XCTAssertEqual(byCategory.first { $0.category == .groceries }?.amountMinor, 2_000)
        XCTAssertEqual(byCategory.first { $0.category == .home }?.amountMinor, 1_000)
    }

    func testAPaymentThatIsntSplitOrDoesntAddUpIsReadWhole() {
        XCTAssertEqual(TransactionSplit.payments(for: payment(), split: nil), [payment()])
        XCTAssertEqual(TransactionSplit.payments(for: payment(), split: split((2_000, .groceries), (500, .home))), [payment()],
                       "Never count money twice or lose it")
        XCTAssertEqual(TransactionSplit.payments(for: payment(), split: .removed(fromAmountMinor: 2_500)), [payment()])
    }

    func testOnlyMoneyOutCanBeSplit() {
        XCTAssertTrue(TransactionSplit.canSplit(payment()))
        XCTAssertFalse(TransactionSplit.canSplit(payment(direction: .credit)))
        XCTAssertFalse(TransactionSplit.canSplit(payment(category: .transfer)))
        XCTAssertFalse(TransactionSplit.canSplit(payment(1)), "A penny can't be shared")
        XCTAssertFalse(TransactionSplit.canSplit(payment(id: "acc:tx1#1")), "A part isn't split again")
    }

    func testADeletedCategoryOfTheUsersReadsAsOther() {
        let part = TransactionSplit.Part(amountMinor: 100, categoryRaw: "custom-gone")
        XCTAssertEqual(part.category, .other)
    }

    // MARK: Bank updates

    func testABankUpdateKeepsTheSplitWhileTheAmountIsTheSame() {
        let split = split((2_000, .groceries), (1_000, .home))
        XCTAssertEqual(split.afterBankUpdate(oldAmountMinor: 3_000, newAmountMinor: 3_000), split)
    }

    func testANewAmountRemovesTheSplitAndRemembersTheOldAmount() {
        let after = split((2_000, .groceries), (1_000, .home)).afterBankUpdate(oldAmountMinor: 3_000, newAmountMinor: 3_250)

        XCTAssertTrue(after.parts.isEmpty)
        XCTAssertEqual(after.removedFromAmountMinor, 3_000)
        XCTAssertFalse(after.isValid(totalMinor: 3_250))
        // Another change keeps the first amount the user split.
        XCTAssertEqual(after.afterBankUpdate(oldAmountMinor: 3_250, newAmountMinor: 3_300).removedFromAmountMinor, 3_000)
    }

    func testChangingOnePartsCategory() {
        let split = split((2_000, .groceries), (1_000, .home))
        XCTAssertEqual(split.settingCategory(.shopping, ofPart: 2).parts.map(\.category), [.groceries, .shopping])
        XCTAssertEqual(split.settingCategory(.shopping, ofPart: 3), split)
    }

    // MARK: Storage

    func testStorageRoundTrip() {
        let split = split((2_000, .groceries), (1_000, .home))
        XCTAssertEqual(TransactionSplit.decoded(from: split.encoded()), split)
        let removed = TransactionSplit.removed(fromAmountMinor: 3_000)
        XCTAssertEqual(TransactionSplit.decoded(from: removed.encoded()), removed)
        XCTAssertNil(TransactionSplit.decoded(from: nil))
        XCTAssertNil(TransactionSplit.decoded(from: Data("nope".utf8)))
    }
}
