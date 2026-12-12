import XCTest

/// The "add a widget" guide, shown in UI tests only when `-UITestWidgetGuide` asks for it (it
/// then appears straight away, without the week of use or the check for installed widgets).
final class WidgetGuideUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testGuideShowsTheWidgetsAndCloses() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestWidgetGuide"]
        app.launch()

        let done = app.buttons["widgetGuideDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.staticTexts["See today's spending without opening the app"].exists)
        XCTAssertTrue(app.buttons["widgetGuideDontShowAgain"].exists)

        // The steps sit low on an iPhone SE: scroll to the last one.
        let lockScreenStep = app.descendants(matching: .any)["widgetGuideLastStep"].firstMatch
        for _ in 0..<6 where !(lockScreenStep.exists && lockScreenStep.isHittable) {
            app.swipeUp()
        }
        XCTAssertTrue(lockScreenStep.isHittable, app.debugDescription)

        // "Don't show again" closes it and leaves the tabs.
        let dontShow = app.buttons["widgetGuideDontShowAgain"]
        for _ in 0..<4 where !dontShow.isHittable {
            app.swipeUp()
        }
        dontShow.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: done)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 5), .completed, app.debugDescription)
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
    }

    @MainActor
    func testTheGuideStaysAwayWithoutBeingAskedFor() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["widgetGuideDone"].waitForExistence(timeout: 3))
    }
}
