import XCTest

/// Settings → Bank accounts: each account of a bank has a "Count in spending" switch, on at first.
final class AccountScopeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAnAccountCanBeLeftOutOfSpending() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        // Today's refresh syncs the mock bank, which fetches its accounts' balances too.
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        let toggle = app.switches.matching(identifier: "accountCountsInSpending").firstMatch
        for _ in 0..<10 where !(toggle.exists && toggle.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(toggle.value as? String, "1")
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertTrue(NSPredicate(format: "value == %@", "0").evaluate(with: toggle) || {
            _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "0"), object: toggle)], timeout: 3)
            return toggle.value as? String == "0"
        }())
    }
}
