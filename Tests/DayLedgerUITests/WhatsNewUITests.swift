import XCTest

/// "What's new" after an update. UI tests never count as an update, so `-UITestWhatsNew` asks
/// for the newest version's items.
final class WhatsNewUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testWhatsNewShowsOnceAskedAndCloses() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestWhatsNew"]
        app.launch()

        let continueButton = app.buttons["whatsNewContinue"]
        XCTAssertTrue(continueButton.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.descendants(matching: .any)["whatsNew.rollover"].firstMatch.exists, app.debugDescription)
        continueButton.tap()

        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: continueButton)
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, app.debugDescription)
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testUITestsDontShowItUnasked() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["whatsNewContinue"].exists)
    }
}
