import XCTest

/// Places → Spending (Plan 2 task 26): the switch between visits and the spending map. UI tests
/// have no visits, so the page says why it's empty.
final class SpendingMapUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPlacesSwitchesToTheSpendingMap() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)

        app.tabBars.buttons["Places"].tap()
        XCTAssertTrue(app.navigationBars["Places"].waitForExistence(timeout: 5), app.debugDescription)
        let spending = app.segmentedControls["placesMode"].buttons["Spending"]
        XCTAssertTrue(spending.waitForExistence(timeout: 5), app.debugDescription)
        spending.tap()

        let empty = app.descendants(matching: .any)["spendingMapEmpty"].firstMatch
        XCTAssertTrue(empty.waitForExistence(timeout: 5), app.debugDescription)

        app.segmentedControls["placesMode"].buttons["Visits"].tap()
        XCTAssertFalse(empty.waitForExistence(timeout: 2))
    }
}
