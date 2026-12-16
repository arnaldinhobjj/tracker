import Foundation
import XCTest
@testable import SharedModels

final class ExpectedRefundsTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_797_336_000)

    private func day(_ n: Double) -> Date { start.addingTimeInterval(n * 86_400) }

    private func transaction(_ id: String, _ merchant: String, _ minor: Int, _ direction: TransactionDirection, on date: Date) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: minor, direction: direction,
                        bankCategory: "PURCHASE", category: .shopping, timestamp: date, hasTime: true, isPending: false)
    }

    func testARefundFromTheSameMerchantWithinSixtyDaysMarksItReceived() {
        var refunds = ExpectedRefunds()
        let shoes = transaction("p1", "ASOS.COM", 6_000, .debit, on: day(0))
        refunds.expect(shoes, expectedMinor: nil, paymentKey: "k1", now: day(0))
        XCTAssertEqual(refunds.outstandingMinor, 6_000)

        // Another merchant, money out, and too much don't count.
        let others = [
            transaction("r0", "Zara", 6_000, .credit, on: day(3)),
            transaction("r1", "ASOS", 6_000, .debit, on: day(3)),
            transaction("r2", "ASOS", 7_000, .credit, on: day(3)),
        ]
        XCTAssertTrue(refunds.match(others, now: day(4)).isEmpty)

        let received = refunds.match(others + [transaction("r3", "Asos.com Ltd", 6_000, .credit, on: day(10))], now: day(11))
        XCTAssertEqual(received.map(\.id), ["p1"])
        XCTAssertEqual(refunds.item(for: "p1")?.refundID, "r3")
        XCTAssertTrue(refunds.outstanding.isEmpty)
    }

    func testPartOfAPaymentAndTheWindow() {
        var refunds = ExpectedRefunds()
        let dinner = transaction("p1", "Dishoom", 9_000, .debit, on: day(0))
        refunds.expect(dinner, expectedMinor: 3_000, paymentKey: "k", now: day(0))
        XCTAssertEqual(refunds.outstandingMinor, 3_000)
        XCTAssertTrue(refunds.match([transaction("r1", "Dishoom", 3_500, .credit, on: day(2))], now: day(2)).isEmpty,
                      "More than expected isn't this refund")
        XCTAssertTrue(refunds.match([transaction("r2", "Dishoom", 3_000, .credit, on: day(61))], now: day(61)).isEmpty,
                      "After 60 days it isn't matched")
        XCTAssertEqual(refunds.match([transaction("r3", "Dishoom", 2_500, .credit, on: day(20))], now: day(20)).count, 1)
    }

    func testEachRefundSettlesOnePaymentOldestFirst() {
        var refunds = ExpectedRefunds()
        refunds.expect(transaction("p1", "Amazon", 2_000, .debit, on: day(0)), expectedMinor: nil, paymentKey: "a", now: day(0))
        refunds.expect(transaction("p2", "Amazon", 2_000, .debit, on: day(1)), expectedMinor: nil, paymentKey: "b", now: day(1))
        let received = refunds.match([transaction("r1", "Amazon", 2_000, .credit, on: day(5))], now: day(5))
        XCTAssertEqual(received.map(\.id), ["p1"])
        XCTAssertEqual(refunds.outstanding.map(\.id), ["p2"])
        // The same refund doesn't settle the second one later.
        XCTAssertTrue(refunds.match([transaction("r1", "Amazon", 2_000, .credit, on: day(5))], now: day(6)).isEmpty)
    }

    func testExpectingKeepsWhenItWasMarkedAndIgnoresMoneyIn() {
        var refunds = ExpectedRefunds()
        let payment = transaction("p1", "Argos", 5_000, .debit, on: day(0))
        refunds.expect(payment, expectedMinor: 9_999, paymentKey: "k", now: day(1))
        XCTAssertNil(refunds.item(for: "p1")?.expectedMinor, "More than the payment means all of it")
        refunds.expect(payment, expectedMinor: 1_000, paymentKey: "k", now: day(5))
        XCTAssertEqual(refunds.item(for: "p1")?.markedAt, day(1))
        XCTAssertEqual(ExpectedRefunds.reminderDate(for: refunds.item(for: "p1")!), day(15))
        XCTAssertNil(refunds.expect(transaction("c1", "Argos", 5_000, .credit, on: day(0)), expectedMinor: nil, paymentKey: "k", now: day(0)))
        refunds.remove(paymentID: "p1")
        XCTAssertTrue(refunds.items.isEmpty)
    }

    func testReceivedRefundsAreForgottenAfterNinetyDaysAndItSurvivesSaving() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ExpectedRefundsTests.\(UUID().uuidString)"))
        var refunds = ExpectedRefunds()
        refunds.expect(transaction("p1", "Boots", 1_000, .debit, on: day(0)), expectedMinor: nil, paymentKey: "k", now: day(0))
        refunds.match([transaction("r1", "Boots", 1_000, .credit, on: day(2))], now: day(2))
        refunds.save(to: defaults)
        var loaded = ExpectedRefunds.load(from: defaults)
        XCTAssertEqual(loaded, refunds)
        loaded.match([], now: day(100))
        XCTAssertTrue(loaded.items.isEmpty)
    }
}
