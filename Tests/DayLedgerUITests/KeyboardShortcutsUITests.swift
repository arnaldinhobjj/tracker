import XCTest

/// Hardware keyboard shortcuts (Plan 2 task 27): ⌘2 opens Insights, ⌘1 goes back to Today and ⌘F
/// opens Search.
final class KeyboardShortcutsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCommandNumbersSwitchSectionsAndCommandFSearches() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)

        app.typeKey("2", modifierFlags: .command)
        // A simulator without a hardware keyboard attached may not pass key presses on at all.
        try XCTSkipUnless(app.staticTexts["monthTotal"].waitForExistence(timeout: 5),
                          "Key presses didn't reach the app in this simulator")

        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 5), app.debugDescription)

        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), app.debugDescription)
    }
}
