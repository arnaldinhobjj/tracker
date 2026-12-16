import XCTest
@testable import DayLedger

final class AccountSheetUITestFlagTests: XCTestCase {
    func testTheFlagOpensASheetOnlyInUITests() {
        let arguments = ["-UITestMockData", AccountSheet.uiTestArgument, "paywall"]
        XCTAssertEqual(AccountSheet.forUITest(isUITesting: true, arguments: arguments), .paywall)
        XCTAssertEqual(AccountSheet.forUITest(isUITesting: true, arguments: [AccountSheet.uiTestArgument, "signIn"]), .signIn)
        XCTAssertNil(AccountSheet.forUITest(isUITesting: false, arguments: arguments), "Never outside UI tests")
        XCTAssertNil(AccountSheet.forUITest(isUITesting: true, arguments: [AccountSheet.uiTestArgument]))
        XCTAssertNil(AccountSheet.forUITest(isUITesting: true, arguments: [AccountSheet.uiTestArgument, "nonsense"]))
        XCTAssertNil(AccountSheet.forUITest(isUITesting: true, arguments: ["-UITestMockData"]))
    }
}
