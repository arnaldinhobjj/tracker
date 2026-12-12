import SharedModels
import XCTest
@testable import DayLedger

/// The "Give a free month" row only shows when the build has both an offer code and an App ID.
final class InviteConfigurationTests: XCTestCase {
    private func configuration(code: String, appStoreID: String) -> AppConfiguration {
        AppConfiguration(trueLayerClientID: "", trueLayerClientSecret: "", trueLayerEnvironment: "sandbox",
                         googleClientID: "", appGroupID: "", inviteOfferCode: code, appStoreID: appStoreID)
    }

    func testNoInviteUntilBothValuesAreSet() {
        XCTAssertNil(configuration(code: "", appStoreID: "").inviteOffer)
        XCTAssertNil(configuration(code: "FRIEND", appStoreID: "").inviteOffer)
        XCTAssertNil(configuration(code: "", appStoreID: "1234567890").inviteOffer)
    }

    func testAConfiguredInviteLinksToTheAppStore() {
        let offer = configuration(code: "friend", appStoreID: "1234567890").inviteOffer
        XCTAssertEqual(offer?.redeemURL.absoluteString,
                       "https://apps.apple.com/redeem?ctx=offercodes&id=1234567890&code=FRIEND")
    }

    func testTheTestBundleHasNoInvite() {
        // CI builds leave DL_INVITE_OFFER_CODE empty, so the share row stays hidden.
        XCTAssertNil(AppConfiguration.fromBundle().inviteOffer)
    }
}
