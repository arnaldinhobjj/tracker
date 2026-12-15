import XCTest

/// Today's "Updated N min ago" line, and the banner after a failed bank update.
final class SyncStatusUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testFailedUpdateShowsWhyAndTryAgainRecovers() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestBankUpdateFails"]
        app.launch()

        let banner = app.descendants(matching: .any)["todaySyncProblem"].firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["You're offline"].exists, app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["todaySyncStatus"].exists, "Nothing has updated yet")

        app.buttons["todaySyncRetry"].tap()

        let status = app.descendants(matching: .any)["todaySyncStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(status.label.hasPrefix("Updated"), "Status was \(status.label)")
        XCTAssertTrue(banner.waitForNonExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testEndedAccessOffersReconnect() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestBankAccessEnded"]
        app.launch()

        XCTAssertTrue(app.buttons["todaySyncReconnect"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["Reconnect Mock Bank"].exists, app.debugDescription)
    }

    @MainActor
    func testSuccessfulUpdateShowsFreshness() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        let status = app.descendants(matching: .any)["todaySyncStatus"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertEqual(status.label, "Updated just now")
        XCTAssertFalse(app.descendants(matching: .any)["todaySyncProblem"].exists)
    }
}
