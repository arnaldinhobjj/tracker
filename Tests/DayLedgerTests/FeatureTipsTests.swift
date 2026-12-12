import XCTest
@testable import DayLedger

final class FeatureTipsTests: XCTestCase {
    func testTipsAreOffUnderUITests() {
        XCTAssertFalse(FeatureTips.isEnabled(arguments: ["DayLedger", "-UITestMockData"]))
        XCTAssertFalse(FeatureTips.isEnabled(arguments: ["DayLedger", "-UITestMockData", "-UITestRecap"]))
    }

    func testTipsAreOnInANormalLaunch() {
        XCTAssertTrue(FeatureTips.isEnabled(arguments: ["DayLedger"]))
        XCTAssertTrue(FeatureTips.isEnabled(arguments: []))
    }

    /// TipKit stores whether a tip was shown under its id: two tips sharing one would hide each other.
    func testEveryTipHasItsOwnID() {
        XCTAssertEqual(FeatureTips.allIDs.count, 4)
        XCTAssertEqual(Set(FeatureTips.allIDs).count, FeatureTips.allIDs.count)
        XCTAssertTrue(FeatureTips.allIDs.allSatisfy { $0.hasPrefix("tip.") })
    }
}
