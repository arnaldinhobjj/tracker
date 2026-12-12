import XCTest
@testable import SharedModels

final class InviteOfferTests: XCTestCase {
    func testAnUnconfiguredBuildHasNoInvite() {
        XCTAssertNil(InviteOffer(code: "", appStoreID: ""))
        XCTAssertNil(InviteOffer(code: "FRIEND", appStoreID: ""))
        XCTAssertNil(InviteOffer(code: "", appStoreID: "1234567890"))
        XCTAssertNil(InviteOffer(code: "   ", appStoreID: "1234567890"))
    }

    func testCodesAreTrimmedAndUpperCased() {
        let offer = InviteOffer(code: "  dayLedgerFriend\n", appStoreID: " 1234567890 ")
        XCTAssertEqual(offer?.code, "DAYLEDGERFRIEND")
        XCTAssertEqual(offer?.appStoreID, "1234567890")
    }

    func testCodesTakeOnlyLettersAndDigits() {
        XCTAssertNotNil(InviteOffer(code: "FRIEND2027", appStoreID: "1"))
        XCTAssertNil(InviteOffer(code: "FREE MONTH", appStoreID: "1"))
        XCTAssertNil(InviteOffer(code: "FREE-MONTH", appStoreID: "1"))
        XCTAssertNil(InviteOffer(code: "FRIEND&id=2", appStoreID: "1"))
        XCTAssertNil(InviteOffer(code: "CAFÉ", appStoreID: "1"))
    }

    func testCodesAreAtMostSixtyFourCharacters() {
        XCTAssertNotNil(InviteOffer(code: String(repeating: "A", count: 64), appStoreID: "1"))
        XCTAssertNil(InviteOffer(code: String(repeating: "A", count: 65), appStoreID: "1"))
    }

    func testTheAppIDIsDigitsOnly() {
        XCTAssertNil(InviteOffer(code: "FRIEND", appStoreID: "id1234567890"))
        XCTAssertNil(InviteOffer(code: "FRIEND", appStoreID: "$(DL_APP_STORE_ID)"))
    }

    func testTheLinkIsApplesOfferCodeRedemptionLink() {
        let offer = InviteOffer(code: "friend", appStoreID: "1234567890")!
        XCTAssertEqual(offer.redeemURL.absoluteString,
                       "https://apps.apple.com/redeem?ctx=offercodes&id=1234567890&code=FRIEND")
    }

    func testTheMessageGivesTheCodeAndNoFigures() {
        let message = InviteOffer(code: "friend", appStoreID: "1")!.shareMessage
        XCTAssertTrue(message.contains("FRIEND"))
        XCTAssertTrue(message.contains("free month"))
        XCTAssertFalse(message.contains("£"))
    }
}
