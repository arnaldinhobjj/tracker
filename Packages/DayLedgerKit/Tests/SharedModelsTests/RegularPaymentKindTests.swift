@testable import SharedModels
import XCTest

final class RegularPaymentKindTests: XCTestCase {
    private func payment(_ merchant: String, _ category: SpendCategory, _ pence: Int,
                         cadence: RecurringPayment.Cadence = .monthly, dueInDays: Int = 10) -> RecurringPayment {
        let paid = Date(timeIntervalSince1970: 1_700_000_000)
        return RecurringPayment(merchant: merchant, category: category, cadence: cadence, amountMinor: pence, occurrences: 3,
                                lastPaid: paid, nextExpected: paid.addingTimeInterval(Double(dueInDays) * 24 * 60 * 60))
    }

    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "RegularPaymentKindTests.\(UUID().uuidString)")
    }

    func testSubscriptionsAreTheSubscriptionsCategoryOrAKnownService() {
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Some App", .subscriptions, 499)), .subscription)
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("NETFLIX.COM", .entertainment, 1_099)), .subscription,
                       "A service with a cancel guide is a subscription whatever its category")
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Spotify P2A4B6", .other, 1_199)), .subscription)
    }

    func testEverythingElseIsABill() {
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Oakfield Lettings", .home, 95_000)), .bill)
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Octopus Energy", .bills, 8_400)), .bill)
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Leeds City Council", .bills, 15_000)), .bill)
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("EE Mobile", .bills, 2_200)), .bill)
        XCTAssertEqual(RegularPaymentKind.suggested(for: payment("Window Cleaner", .other, 1_500)), .bill)
    }

    func testSplitKeepsOrderAndTotalsEachGroup() {
        let netflix = payment("Netflix", .subscriptions, 1_099, dueInDays: 2)
        let rent = payment("Oakfield Lettings", .home, 95_000, dueInDays: 5)
        let spotify = payment("Spotify", .subscriptions, 1_199, dueInDays: 8)
        let insurance = payment("Aviva", .bills, 12_000, cadence: .yearly, dueInDays: 40)
        let split = RegularPaymentKinds().split([netflix, rent, spotify, insurance])

        XCTAssertEqual(split.subscriptions, [netflix, spotify])
        XCTAssertEqual(split.bills, [rent, insurance])
        XCTAssertEqual(split.monthlyTotalMinor(.subscription), 2_298)
        XCTAssertEqual(split.yearlyTotalMinor(.subscription), 27_576)
        XCTAssertEqual(split.monthlyTotalMinor(.bill), 96_000, "A yearly £120 counts as £10 a month")
        XCTAssertEqual(split.yearlyTotalMinor(.bill), 1_152_000)
    }

    func testASwitchedPaymentMovesGroupAndIsRemembered() {
        let gym = payment("Riverside Leisure Centre", .health, 2_499)
        var kinds = RegularPaymentKinds(defaults: defaults)
        XCTAssertEqual(kinds.kind(of: gym), .bill)

        kinds.set(.subscription, for: gym)
        kinds.save(to: defaults)
        let reloaded = RegularPaymentKinds(defaults: defaults)
        XCTAssertEqual(reloaded.kind(of: gym), .subscription)
        XCTAssertEqual(reloaded.split([gym]).subscriptions, [gym])
        XCTAssertTrue(reloaded.split([gym]).bills.isEmpty)
    }

    func testSwitchingBackForgetsTheChoice() {
        let netflix = payment("Netflix", .subscriptions, 1_099)
        var kinds = RegularPaymentKinds()
        kinds.set(.bill, for: netflix)
        XCTAssertEqual(kinds.kind(of: netflix), .bill)
        kinds.set(.subscription, for: netflix)
        XCTAssertTrue(kinds.chosen.isEmpty)

        kinds.save(to: defaults)
        XCTAssertNil(defaults.object(forKey: RegularPaymentKinds.defaultsKey), "Nothing to keep, nothing stored")
    }

    func testUnreadableStoredValuesAreIgnored() {
        defaults.set(["netflix|monthly": "bill", "x|weekly": "something"], forKey: RegularPaymentKinds.defaultsKey)
        let kinds = RegularPaymentKinds(defaults: defaults)
        XCTAssertEqual(kinds.chosen, ["netflix|monthly": .bill])
        XCTAssertEqual(kinds.kind(of: payment("Netflix", .subscriptions, 1_099)), .bill)
    }

    func testOtherKind() {
        XCTAssertEqual(RegularPaymentKind.subscription.other, .bill)
        XCTAssertEqual(RegularPaymentKind.bill.other, .subscription)
    }
}
