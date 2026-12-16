import XCTest
@testable import DayLedger

/// Settings → Help & feedback: the prefilled support email and the review link.
final class SupportSectionTests: XCTestCase {
    private let message = SupportMessage(appVersion: "2.3", build: "117", systemVersion: "18.2", deviceModel: "iPhone17,3")

    func testTheEmailHoldsOnlyAppAndDeviceDetails() {
        XCTAssertEqual(message.recipient, SupportMessage.supportAddress)
        XCTAssertEqual(message.subject, "DayLedger support")
        XCTAssertTrue(message.body.hasSuffix("App version: 2.3 (117)\niOS: 18.2\nDevice: iPhone17,3"), message.body)
        // Room to write above the details.
        XCTAssertTrue(message.body.hasPrefix("\n\n\n"))
    }

    func testTheMailtoLinkCarriesTheSameEmail() throws {
        let url = try XCTUnwrap(message.mailtoURL)
        XCTAssertEqual(url.scheme, "mailto")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, SupportMessage.supportAddress)
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(items["subject"], message.subject)
        XCTAssertEqual(items["body"], message.body)
    }

    func testRateNeedsANumericAppID() {
        XCTAssertNil(SupportLinks(privacyURL: nil, appStoreID: "").writeReviewURL)
        XCTAssertNil(SupportLinks(privacyURL: nil, appStoreID: "  ").writeReviewURL)
        XCTAssertNil(SupportLinks(privacyURL: nil, appStoreID: "abc").writeReviewURL)
        XCTAssertEqual(SupportLinks(privacyURL: nil, appStoreID: "1234567890").writeReviewURL?.absoluteString,
                       "https://apps.apple.com/app/id1234567890?action=write-review")
    }

    @MainActor
    func testTheCurrentMessageNamesThisBuild() {
        let current = SupportMessage.current()
        XCTAssertFalse(current.appVersion.isEmpty)
        XCTAssertFalse(current.systemVersion.isEmpty)
        XCTAssertFalse(current.deviceModel.isEmpty)
    }
}
