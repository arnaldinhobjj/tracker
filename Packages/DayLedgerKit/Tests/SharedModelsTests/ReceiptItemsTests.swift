@testable import SharedModels
import XCTest

final class ReceiptItemsTests: XCTestCase {
    private let receipt = [
        "PIZZA EXPRESS",
        "Table 12   Covers 3",
        "Margherita 12.95",
        "Sloppy Giuseppe £14.50",
        "2 x Peroni 11.00",
        "Dough balls 5,95",
        "SUBTOTAL 44.40",
        "Service charge 12.5% 5.55",
        "VAT 7.40",
        "TOTAL £49.95",
        "VISA CONTACTLESS 49.95",
        "Thank you!",
    ]

    func testItemsArePricedLinesWithoutTotalsTaxOrPayment() {
        let items = ReceiptItems.parse(lines: receipt)
        XCTAssertEqual(items.map(\.name), ["Margherita", "Sloppy Giuseppe", "2 x Peroni", "Dough balls"])
        XCTAssertEqual(items.map(\.amountMinor), [1_295, 1_450, 1_100, 595])
        XCTAssertEqual(items.first?.id, 2, "Its line on the receipt")
        XCTAssertEqual(ReceiptItems.parse(lines: ["12.00", "Refund -3.00", "Free 0.00"]), [], "No name, negative or nothing")
    }

    func testTheShareIsTheTickedItemsAndNeverMoreThanThePayment() {
        let items = ReceiptItems.parse(lines: receipt)
        XCTAssertEqual(ReceiptItems.share(of: items, ticked: [2, 4], paymentMinor: 4_995), 1_295 + 1_100)
        XCTAssertEqual(ReceiptItems.share(of: items, ticked: Set(items.map(\.id)), paymentMinor: 3_000), 3_000)
    }

    func testTheSplitCountsTheUsersShareOnly() throws {
        let split = try XCTUnwrap(ReceiptItems.split(paymentMinor: 4_995, shareMinor: 1_500, category: .eatingOut))
        XCTAssertEqual(split.parts.map(\.amountMinor), [1_500, 3_495])
        XCTAssertTrue(split.isValid(totalMinor: 4_995))
        XCTAssertEqual(split.parts.map(\.countsInSpending), [true, false])
        XCTAssertNil(ReceiptItems.split(paymentMinor: 4_995, shareMinor: 0, category: .eatingOut))
        XCTAssertNil(ReceiptItems.split(paymentMinor: 4_995, shareMinor: 4_995, category: .eatingOut))

        let payment = BankTransaction(id: "acc:1", accountID: "acc", merchant: "Pizza Express", rawDescription: "PIZZA EXPRESS",
                                      amountMinor: 4_995, direction: .debit, bankCategory: "PURCHASE", category: .eatingOut,
                                      timestamp: Date(), hasTime: true, isPending: false)
        let parts = TransactionSplit.payments(for: payment, split: split)
        XCTAssertEqual(SpendingCalculator.netSpendMinor(parts), 1_500, "Only the user's share is spending")
        XCTAssertEqual(parts.map(\.isExcludedFromSpending), [false, true])
    }

    func testAnOlderSplitWithoutTheFlagStillCounts() throws {
        let old = try XCTUnwrap(TransactionSplit.decoded(from: Data(#"{"parts":[{"amountMinor":100,"categoryRaw":"groceries"},{"amountMinor":200,"categoryRaw":"home"}]}"#.utf8)))
        XCTAssertEqual(old.parts.map(\.countsInSpending), [true, true])
        XCTAssertFalse(String(data: try XCTUnwrap(TransactionSplit.even(totalMinor: 300, count: 2, category: .home).encoded()), encoding: .utf8)!
            .contains("excluded"), "A split that counts in full is stored as before")
    }

    func testTheRequestLinkAndMessage() throws {
        XCTAssertEqual(PaymentRequest.link(from: "paypal.me/sam")?.absoluteString, "https://paypal.me/sam")
        XCTAssertEqual(PaymentRequest.link(from: " https://monzo.me/sam ")?.absoluteString, "https://monzo.me/sam")
        XCTAssertNil(PaymentRequest.link(from: "https://example.com/sam"), "Only PayPal.me and Monzo.me")
        XCTAssertNil(PaymentRequest.link(from: "paypal.me"))
        let link = try XCTUnwrap(PaymentRequest.link(from: "monzo.me/sam"))
        XCTAssertEqual(PaymentRequest.link(link, amountMinor: 1_850).absoluteString, "https://monzo.me/sam/18.50")
        XCTAssertEqual(PaymentRequest.perPerson(othersMinor: 1_000, people: 3), 334, "Rounded up")
        let message = PaymentRequest.message(merchant: "Pizza Express", shareMinor: 1_850, link: link)
        XCTAssertTrue(message.contains("£18.50"))
        XCTAssertTrue(message.hasSuffix("https://monzo.me/sam/18.50"))
        XCTAssertFalse(PaymentRequest.message(merchant: "Pizza Express", shareMinor: 1_850, link: nil).contains("http"))
    }
}
