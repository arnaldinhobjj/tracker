import XCTest
@testable import DayLedger

final class ProLockedPreviewsTests: XCTestCase {
    private let allAccess: [ProAccess] = [.available, .signInRequired, .subscriptionRequired, .checking, .unavailable]

    func testThereIsNothingToPreviewOncePro() {
        XCTAssertNil(ProPreviewAction(access: .available))
    }

    func testSignedOutUsersAreOfferedSignInAndSignedInUsersThePaywall() {
        XCTAssertEqual(ProPreviewAction(access: .signInRequired), .signIn)
        XCTAssertEqual(ProPreviewAction(access: .subscriptionRequired), .paywall)
    }

    func testTheSampleIsShownOnlyWhenItsButtonCanUnlockPro() {
        XCTAssertEqual(ProPreviewAction(access: .checking), .checking)
        XCTAssertEqual(ProPreviewAction(access: .unavailable), .unavailable)
        XCTAssertTrue(ProPreviewAction.signIn.showsSample)
        XCTAssertTrue(ProPreviewAction.paywall.showsSample)
        XCTAssertFalse(ProPreviewAction.checking.showsSample, "A subscriber never sees a locked preview while their plan loads")
        XCTAssertFalse(ProPreviewAction.unavailable.showsSample, "No teaser for something this build can't sell")
    }

    /// The button's wording and the sheet `requestPro()` opens must agree.
    func testTheButtonOpensTheSheetItNames() {
        for access in allAccess {
            switch ProPreviewAction(access: access) {
            case .signIn:
                XCTAssertEqual(AppGate.sheet(toUnlock: access), .signIn)
            case .paywall:
                XCTAssertEqual(AppGate.sheet(toUnlock: access), .paywall)
            case .unavailable, nil:
                XCTAssertNil(AppGate.sheet(toUnlock: access))
            case .checking:
                break
            }
        }
    }
}
