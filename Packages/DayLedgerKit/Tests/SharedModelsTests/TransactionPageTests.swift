import Foundation
import XCTest
@testable import SharedModels

final class TransactionPageTests: XCTestCase {
    private func payment(_ id: String, _ merchant: String = "Tesco", daysAgo: Double, credit: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: 1_000,
                        direction: credit ? .credit : .debit, bankCategory: "PURCHASE", category: .groceries,
                        timestamp: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400), hasTime: true, isPending: false)
    }

    // MARK: Avatar

    func testInitialsComeFromTheFirstTwoWords() {
        XCTAssertEqual(MerchantAvatar(merchant: "Pure Gym").initials, "PG")
        XCTAssertEqual(MerchantAvatar(merchant: "Tesco").initials, "T")
        XCTAssertEqual(MerchantAvatar(merchant: "transport for london").initials, "TF")
        XCTAssertEqual(MerchantAvatar(merchant: "3 Mobile").initials, "3M")
        XCTAssertEqual(MerchantAvatar(merchant: "  marks & spencer ").initials, "MS")
        XCTAssertEqual(MerchantAvatar(merchant: "NETFLIX.COM").initials, "NC")
        XCTAssertEqual(MerchantAvatar(merchant: "Émile's").initials, "ÉS")
    }

    func testANameWithoutLettersHasNoInitials() {
        XCTAssertEqual(MerchantAvatar(merchant: "").initials, "")
        XCTAssertEqual(MerchantAvatar(merchant: " *** ").initials, "")
        XCTAssertTrue((0..<MerchantAvatar.paletteSize).contains(MerchantAvatar(merchant: "").colorIndex))
    }

    func testTheSameMerchantAlwaysGetsTheSameColour() {
        XCTAssertEqual(MerchantAvatar(merchant: "Pure Gym"), MerchantAvatar(merchant: " pure  GYM!"))
        // Fixed values: the colour mustn't change between launches or app versions.
        XCTAssertEqual(MerchantAvatar.stableHash(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(MerchantAvatar.stableHash("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(MerchantAvatar(merchant: "a").colorIndex, Int(0xaf63_dc4c_8601_ec8c as UInt64 % 8))
    }

    func testMerchantsAreSpreadOverTheColours() {
        let names = ["Tesco", "Pret", "Amazon", "Netflix", "Shell", "Uber", "Boots", "Costa", "Currys", "Greggs",
                     "Waitrose", "Spotify", "Trainline", "Argos", "Aldi", "Lidl", "Apple", "Deliveroo", "PureGym", "TfL"]
        let indexes = names.map { MerchantAvatar(merchant: $0).colorIndex }
        XCTAssertTrue(indexes.allSatisfy { (0..<MerchantAvatar.paletteSize).contains($0) })
        XCTAssertGreaterThanOrEqual(Set(indexes).count, 5)
    }

    // MARK: Links

    func testTheWidgetsLinksAreUnderstood() throws {
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://today"))), .today)
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://today?transaction=abc123"))),
                       .transaction(id: "abc123"))
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(URL(string: "DayLedger://Today?transaction=abc123"))),
                       .transaction(id: "abc123"))
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://today?transaction="))), .today)
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://today?other=1"))), .today)
    }

    func testAnIDWithAwkwardCharactersSurvivesTheLink() throws {
        // Built the way the widget builds its row links.
        let id = "tx 1&b=2/é?#+"
        var components = URLComponents()
        components.scheme = "dayledger"
        components.host = "today"
        components.queryItems = [URLQueryItem(name: "transaction", value: id)]
        XCTAssertEqual(TransactionLink.target(for: try XCTUnwrap(components.url)), .transaction(id: id))
    }

    func testOtherLinksAreLeftAlone() throws {
        XCTAssertNil(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://auth-callback?code=1"))))
        XCTAssertNil(TransactionLink.target(for: try XCTUnwrap(URL(string: "dayledger://truelayer-callback?transaction=1"))))
        XCTAssertNil(TransactionLink.target(for: try XCTUnwrap(URL(string: "https://today?transaction=1"))))
        XCTAssertNil(TransactionLink.target(for: try XCTUnwrap(URL(string: "other://today?transaction=1"))))
    }

    // MARK: Past payments

    func testPastPaymentsAreTheLatestEarlierOnesNewestFirst() {
        let this = payment("this", daysAgo: 10)
        let others = [payment("later", daysAgo: 2), payment("old", daysAgo: 40), payment("recent", daysAgo: 12),
                      payment("refund", daysAgo: 11, credit: true), this]
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: others).map(\.id), ["refund", "recent", "old"])
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: others, limit: 2).map(\.id), ["refund", "recent"])
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: others, limit: 0), [])
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: []), [])
    }

    func testNoMoreThanFivePastPaymentsByDefault() {
        let this = payment("this", daysAgo: 0)
        let others = (1...9).map { payment("p\($0)", daysAgo: Double($0)) }
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: others).map(\.id), ["p1", "p2", "p3", "p4", "p5"])
    }

    func testAPaymentAtTheSameMomentCountsAsPast() {
        let this = payment("this", daysAgo: 3)
        XCTAssertEqual(SpendingInsights.pastPayments(before: this, others: [payment("twin", daysAgo: 3)]).map(\.id), ["twin"])
    }
}
