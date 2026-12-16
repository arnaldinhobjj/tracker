import Foundation
import XCTest
@testable import SharedModels

final class WatchPaymentTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_336_000)

    private var glance: WatchGlance {
        WatchGlance(day: now, generatedAt: now, spentTodayMinor: 0, transactionCount: 0, leftTodayMinor: nil,
                    streak: nil, hasBankConnection: true)
    }

    private func payment(_ id: String, _ merchant: String, _ category: SpendCategory, minutesAgo: Double,
                         direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: 500, direction: direction,
                        bankCategory: "PURCHASE", category: category,
                        timestamp: now.addingTimeInterval(-minutesAgo * 60), hasTime: true, isPending: false)
    }

    func testRequestRoundTripsThroughAMessage() throws {
        let request = WatchPaymentRequest(id: "w1", amountMinor: 450, merchant: "Market stall", categoryID: "cash", date: now)
        XCTAssertEqual(WatchPaymentRequest(message: request.message), request)
        XCTAssertNil(WatchPaymentRequest(message: ["other": 1]))
        var newer = request.message
        newer[WatchPaymentRequest.versionKey] = 2
        XCTAssertNil(WatchPaymentRequest(message: newer), "A newer format isn't read")
        XCTAssertEqual(WatchPaymentReply(message: WatchPaymentReply.noBank.message), .noBank)
    }

    func testValidity() {
        XCTAssertTrue(WatchPaymentRequest(amountMinor: 1, merchant: "A", categoryID: "cash", date: now).isValid)
        XCTAssertFalse(WatchPaymentRequest(amountMinor: 0, merchant: "A", categoryID: "cash", date: now).isValid)
        XCTAssertFalse(WatchPaymentRequest(amountMinor: 100, merchant: "  ", categoryID: "cash", date: now).isValid)
        XCTAssertFalse(WatchPaymentRequest(amountMinor: WatchPaymentRequest.maxAmountMinor + 1, merchant: "A",
                                           categoryID: "cash", date: now).isValid)
    }

    func testCrownMovesInTenPenceSteps() {
        XCTAssertEqual(WatchPaymentRequest.amountMinor(fromCrown: 4.5), 450)
        XCTAssertEqual(WatchPaymentRequest.amountMinor(fromCrown: 4.56), 460)
        XCTAssertEqual(WatchPaymentRequest.amountMinor(fromCrown: 0), 0)
        XCTAssertEqual(WatchPaymentRequest.amountMinor(fromCrown: -3), 0)
        XCTAssertEqual(WatchPaymentRequest.amountMinor(fromCrown: 1_000_000), WatchPaymentRequest.maxAmountMinor)
    }

    func testChoicesOfferRecentMerchantsAndCashFirst() throws {
        let recent = [
            payment("1", "Pret", .eatingOut, minutesAgo: 10),
            payment("2", "Tesco", .groceries, minutesAgo: 20),
            payment("3", "pret", .eatingOut, minutesAgo: 30),
            payment("4", "Salary", .income, minutesAgo: 40, direction: .credit),
            payment("5", "Savings", .transfer, minutesAgo: 50),
            payment("6", "Lidl", .groceries, minutesAgo: 60),
        ]
        let offered: [SpendCategory] = [.groceries, .eatingOut, .coffee, .cash, .other]
        let choices = try XCTUnwrap(glance.withAddChoices(recent: recent, offered: offered, hidesMerchants: false,
                                                          displayName: { $0 == "Tesco" ? "Big shop" : $0 }).addChoices)
        XCTAssertEqual(choices.merchants, ["Pret", "Big shop", "Lidl"], "Newest first, renamed, no repeats, no income or transfers")
        XCTAssertEqual(choices.categories.map(\.id), ["cash", "eatingOut", "groceries", "other"], "Ties by name")
    }

    func testFaceIDHidesMerchantsAndNoBankOffersNothing() {
        let recent = [payment("1", "Pret", .eatingOut, minutesAgo: 10)]
        XCTAssertEqual(glance.withAddChoices(recent: recent, offered: [.cash, .other], hidesMerchants: true).addChoices?.merchants, [])
        var noBank = glance
        noBank.hasBankConnection = false
        XCTAssertNil(noBank.withAddChoices(recent: recent, offered: [.cash], hidesMerchants: false).addChoices)
    }

    func testAnOlderGlanceWithoutChoicesStillDecodes() throws {
        let context = WatchGlance.applicationContext(for: glance)
        let decoded = try XCTUnwrap(WatchGlance.fromApplicationContext(context))
        XCTAssertNil(decoded?.addChoices)
    }
}
