import XCTest

/// Search on the Settings screen (Plan 2 task 37): "Face ID" finds Lock and scrolls to it.
final class SettingsSearchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testSearchingFaceIDOpensTheLockSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 3) {
            // The search field hides under the title until the list is pulled down.
            app.swipeDown(velocity: .slow)
        }
        XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
        field.tap()
        field.typeText("Face ID")

        let result = app.buttons["settingsResult.lock"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["settingsResult.export"].exists)
        result.tap()

        let lock = app.switches["appLock"].firstMatch
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND hittable == true"), object: lock)
        XCTAssertEqual(XCTWaiter().wait(for: [shown], timeout: 5), .completed, app.debugDescription)
    }
}
