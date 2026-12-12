import XCTest
@testable import SharedModels

final class WinBackOfferTests: XCTestCase {
    private let year = WinBackOffer.Period(unit: .year, value: 1)
    private let month = WinBackOffer.Period(unit: .month, value: 1)

    /// The offer in DayLedger.storekit: the first year for £19.99 instead of £39.99.
    private var halfPriceYear: WinBackOffer {
        WinBackOffer(id: "app.dayledger.pro.yearly.winback", paymentMode: .payAsYouGo, price: Decimal(string: "19.99")!,
                     displayPrice: "£19.99", period: year, periodCount: 1)
    }

    private func offer(_ id: String) -> WinBackOffer {
        WinBackOffer(id: id, paymentMode: .payAsYouGo, price: 1, displayPrice: "£1.00", period: month, periodCount: 1)
    }

    // MARK: Who counts as lapsed

    func testNeverLapsedWhileProIsActive() {
        XCTAssertFalse(WinBack.isLapsed(isEntitled: true, serverSaysExpired: true, storeSaysExpired: true, hasOffer: true))
    }

    func testSomeoneWhoNeverSubscribedIsNotLapsed() {
        XCTAssertFalse(WinBack.isLapsed(isEntitled: false, serverSaysExpired: false, storeSaysExpired: false, hasOffer: false))
    }

    func testAnyOneSignMakesSomeoneLapsed() {
        XCTAssertTrue(WinBack.isLapsed(isEntitled: false, serverSaysExpired: true, storeSaysExpired: false, hasOffer: false))
        XCTAssertTrue(WinBack.isLapsed(isEntitled: false, serverSaysExpired: false, storeSaysExpired: true, hasOffer: false))
        XCTAssertTrue(WinBack.isLapsed(isEntitled: false, serverSaysExpired: false, storeSaysExpired: false, hasOffer: true))
    }

    // MARK: Choosing the offer

    func testBestOfferIsTheFirstEligibleOneThePlanHas() {
        let offers = [offer("a"), offer("b"), offer("c")]
        XCTAssertEqual(WinBack.bestOffer(eligibleIDs: ["c", "a"], among: offers)?.id, "c")
        // "x" belongs to the other plan, so the next eligible one is used.
        XCTAssertEqual(WinBack.bestOffer(eligibleIDs: ["x", "b"], among: offers)?.id, "b")
    }

    func testNoOfferWhenNotEligibleOrThePlanHasNone() {
        XCTAssertNil(WinBack.bestOffer(eligibleIDs: [], among: [offer("a")]))
        XCTAssertNil(WinBack.bestOffer(eligibleIDs: ["a"], among: []))
        XCTAssertNil(WinBack.bestOffer(eligibleIDs: ["z"], among: [offer("a")]))
    }

    // MARK: Saving

    func testHalfPriceYearSavesFiftyPercent() {
        // (39.99 - 19.99) / 39.99 = 50.01%, rounded down.
        XCTAssertEqual(WinBack.savingPercent(offer: halfPriceYear, regularPrice: Decimal(string: "39.99")!, regularPeriod: year), 50)
    }

    func testSavingIsRoundedDownNotUp() {
        // 3 months at £2.99 instead of £4.99: 40.08% is shown as 40, and 39.9% would be 39.
        let threeMonths = WinBackOffer(id: "m", paymentMode: .payAsYouGo, price: Decimal(string: "2.99")!, displayPrice: "£2.99",
                                       period: month, periodCount: 3)
        XCTAssertEqual(WinBack.savingPercent(offer: threeMonths, regularPrice: Decimal(string: "4.99")!, regularPeriod: month), 40)
        let nearlyForty = WinBackOffer(id: "m", paymentMode: .payAsYouGo, price: Decimal(string: "3.00")!, displayPrice: "£3.00",
                                       period: month, periodCount: 3)
        XCTAssertEqual(WinBack.savingPercent(offer: nearlyForty, regularPrice: Decimal(string: "4.99")!, regularPeriod: month), 39)
    }

    func testPayUpFrontIsComparedOverItsWholeLength() {
        // Six months for £19.99 paid once, against £4.99 a month (£29.94): 33.2% off.
        let sixMonths = WinBackOffer(id: "u", paymentMode: .payUpFront, price: Decimal(string: "19.99")!, displayPrice: "£19.99",
                                     period: WinBackOffer.Period(unit: .month, value: 6), periodCount: 1)
        XCTAssertEqual(sixMonths.totalPrice, Decimal(string: "19.99")!)
        XCTAssertEqual(WinBack.savingPercent(offer: sixMonths, regularPrice: Decimal(string: "4.99")!, regularPeriod: month), 33)
    }

    func testAMonthlyOfferIsComparedWithAYearlyPlanByTheMonth() {
        // One month for £2.00 on a £39.99/year plan (£3.3325 a month): 39.98% off.
        let oneMonth = WinBackOffer(id: "m", paymentMode: .payAsYouGo, price: 2, displayPrice: "£2.00", period: month, periodCount: 1)
        XCTAssertEqual(WinBack.savingPercent(offer: oneMonth, regularPrice: Decimal(string: "39.99")!, regularPeriod: year), 39)
    }

    func testNoSavingWhenTheOfferIsNotCheaper() {
        let samePrice = WinBackOffer(id: "s", paymentMode: .payAsYouGo, price: Decimal(string: "39.99")!, displayPrice: "£39.99",
                                     period: year, periodCount: 1)
        XCTAssertNil(WinBack.savingPercent(offer: samePrice, regularPrice: Decimal(string: "39.99")!, regularPeriod: year))
        XCTAssertNil(WinBack.savingPercent(offer: halfPriceYear, regularPrice: 0, regularPeriod: year))
    }

    func testAFreeOfferSavesEverything() {
        let free = WinBackOffer(id: "f", paymentMode: .freeTrial, price: 0, displayPrice: "£0.00", period: month, periodCount: 1)
        XCTAssertEqual(free.totalPrice, 0)
        XCTAssertEqual(WinBack.savingPercent(offer: free, regularPrice: Decimal(string: "4.99")!, regularPeriod: month), 100)
    }

    // MARK: Wording

    func testCopyWithoutAnOffer() {
        let copy = WinBack.copy(offer: nil, regularPrice: Decimal(string: "39.99")!, regularPeriod: year, regularDisplayPrice: "£39.99/year")
        XCTAssertEqual(copy.headline, "Welcome back")
        XCTAssertEqual(copy.subtitle, "Your DayLedger Pro subscription has ended. Resubscribe to turn sync, backup and AI suggestions back on.")
        XCTAssertEqual(copy.button, "Resubscribe")
        XCTAssertEqual(copy.priceLine, "£39.99/year")
        XCTAssertNil(copy.badge)
    }

    func testCopyForTheHalfPriceYear() {
        let copy = WinBack.copy(offer: halfPriceYear, regularPrice: Decimal(string: "39.99")!, regularPeriod: year, regularDisplayPrice: "£39.99/year")
        XCTAssertEqual(copy.headline, "Welcome back")
        XCTAssertEqual(copy.subtitle, "Come back to DayLedger Pro and save 50% on your first year.")
        XCTAssertEqual(copy.button, "Resubscribe and save 50%")
        XCTAssertEqual(copy.priceLine, "£19.99 for the first year, then £39.99/year")
        XCTAssertEqual(copy.badge, "50% off first year")
    }

    func testCopyForSeveralDiscountedMonths() {
        let threeMonths = WinBackOffer(id: "m", paymentMode: .payAsYouGo, price: Decimal(string: "2.99")!, displayPrice: "£2.99",
                                       period: month, periodCount: 3)
        let copy = WinBack.copy(offer: threeMonths, regularPrice: Decimal(string: "4.99")!, regularPeriod: month, regularDisplayPrice: "£4.99/month")
        XCTAssertEqual(copy.subtitle, "Come back to DayLedger Pro and save 40% on your first 3 months.")
        XCTAssertEqual(copy.priceLine, "£2.99 per month for the first 3 months, then £4.99/month")
        XCTAssertEqual(copy.badge, "40% off first 3 months")
    }

    func testCopyForAFreeMonth() {
        let free = WinBackOffer(id: "f", paymentMode: .freeTrial, price: 0, displayPrice: "£0.00", period: month, periodCount: 1)
        let copy = WinBack.copy(offer: free, regularPrice: Decimal(string: "4.99")!, regularPeriod: month, regularDisplayPrice: "£4.99/month")
        XCTAssertEqual(copy.subtitle, "Come back to DayLedger Pro with your first month free.")
        XCTAssertEqual(copy.button, "Resubscribe free for 1 month")
        XCTAssertEqual(copy.priceLine, "Free for 1 month, then £4.99/month")
        XCTAssertEqual(copy.badge, "1 month free")
    }

    func testCopyForAnOfferThatSavesNothingStatesThePriceOnly() {
        let samePrice = WinBackOffer(id: "s", paymentMode: .payUpFront, price: Decimal(string: "39.99")!, displayPrice: "£39.99",
                                     period: year, periodCount: 1)
        let copy = WinBack.copy(offer: samePrice, regularPrice: Decimal(string: "39.99")!, regularPeriod: year, regularDisplayPrice: "£39.99/year")
        XCTAssertEqual(copy.subtitle, "Come back to DayLedger Pro for £39.99 for your first year.")
        XCTAssertEqual(copy.button, "Resubscribe")
        XCTAssertEqual(copy.badge, "Welcome back offer")
    }
}
