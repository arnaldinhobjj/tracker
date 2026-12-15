import UIKit
import XCTest

/// iPad App Store screenshots, taken from the UI-test sample data (no real account). Runs only on
/// an iPad (the "iPad UI tests & screenshots" CI job uses a 13-inch iPad Pro, 2064 × 2752 in
/// portrait). Each screen is kept as an attachment named `ipad-NN-screen`; CI exports them from
/// the result bundle as PNGs.
final class AppStoreScreenshotsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testIPadScreenshots() throws {
        let app = try launch(["-UITestMockData"])

        // 1. Today, with the sidebar beside it.
        open("today", in: app)
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
        snap("ipad-01-today", app)

        // 2. Insights: this month and categories.
        open("insights", in: app)
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 10), app.debugDescription)
        snap("ipad-02-insights", app)

        // 3. Insights further down: balances and the payday forecast.
        let balances = app.descendants(matching: .any)["balancesTotal"].firstMatch
        for _ in 0..<8 where !(balances.exists && balances.isHittable) {
            app.swipeUp()
        }
        snap("ipad-03-balances", app)

        // 4. Places.
        open("places", in: app)
        snap("ipad-04-places", app)

        // 5. Suggestions.
        open("suggest", in: app)
        snap("ipad-05-suggest", app)
    }

    @MainActor
    func testIPadRecapScreenshot() throws {
        let app = try launch(["-UITestMockData", "-UITestRecap"])
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
        let openRecap = app.buttons["openMonthlyRecap"]
        XCTAssertTrue(openRecap.waitForExistence(timeout: 10), app.debugDescription)
        openRecap.tap()
        XCTAssertTrue(app.descendants(matching: .any)["recapPage.total"].firstMatch.waitForExistence(timeout: 10), app.debugDescription)
        snap("ipad-06-recap", app)
    }

    @MainActor
    private func launch(_ arguments: [String]) throws -> XCUIApplication {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad screenshots only")
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        // UK English and the sample budgets, so dates read "Tuesday 15 December" and Today shows
        // what's left to spend.
        app.launchArguments = arguments + ["-UITestBudgets", "-AppleLanguages", "(en-GB)", "-AppleLocale", "en_GB"]
        app.launch()
        return app
    }

    @MainActor
    private func open(_ section: String, in app: XCUIApplication) {
        let row = app.descendants(matching: .any)["sidebar.\(section)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), app.debugDescription)
        row.tap()
    }

    /// Waits for animations to settle, then keeps a full-screen screenshot.
    @MainActor
    private func snap(_ name: String, _ app: XCUIApplication) {
        Thread.sleep(forTimeInterval: 1.5)
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
