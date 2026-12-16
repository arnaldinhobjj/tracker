import XCTest
@testable import DayLedger

final class SettingsSearchTests: XCTestCase {
    func testKeywordsFindTheirSection() {
        XCTAssertEqual(SettingsSearch.results(for: "Face ID"), [.lock])
        XCTAssertEqual(SettingsSearch.results(for: "csv"), [.export])
        XCTAssertEqual(SettingsSearch.results(for: "truelayer"), [.bank])
        XCTAssertTrue(SettingsSearch.results(for: "quiet").contains(.notifications))
    }

    func testCaseAndAccentsDontMatterAndEveryWordMustMatch() {
        XCTAssertEqual(SettingsSearch.results(for: "  NOTIFICATIONS "), [.notifications])
        XCTAssertEqual(SettingsSearch.results(for: "nötifications"), [.notifications])
        XCTAssertEqual(SettingsSearch.results(for: "face banana"), [])
    }

    func testTitleMatchesComeFirstAndEmptyFindsNothing() {
        let privacy = SettingsSearch.results(for: "privacy")
        XCTAssertEqual(privacy.first, .privacy, "The section called Privacy before ones that only mention it")
        XCTAssertTrue(privacy.contains(.lock))
        XCTAssertEqual(SettingsSearch.results(for: "   "), [])
    }
}
