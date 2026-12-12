import XCTest

/// The iPad layout: a sidebar of sections beside the chosen one on regular width, the tab bar on
/// compact width. CI runs an iPhone, so `-UITestSidebarLayout` asks for the sidebar there; the
/// split view then collapses into a stack that opens on the sidebar. On an iPad simulator the
/// sidebar shows without it.
final class IPadLayoutUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSidebarOpensEachSection() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestSidebarLayout"]
        app.launch()

        let settingsRow = app.descendants(matching: .any)["sidebar.settings"].firstMatch
        XCTAssertTrue(settingsRow.waitForExistence(timeout: 15), app.debugDescription)
        for section in ["today", "insights", "places", "suggest"] {
            XCTAssertTrue(app.descendants(matching: .any)["sidebar.\(section)"].firstMatch.exists, section)
        }
        // The sidebar replaces the tab bar.
        XCTAssertFalse(app.tabBars.firstMatch.exists, app.debugDescription)

        settingsRow.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), app.debugDescription)

        // Back to the sections (iPhone: the stack's back button; iPad: the sidebar stays beside).
        let todayRow = app.descendants(matching: .any)["sidebar.today"].firstMatch
        if !(todayRow.exists && todayRow.isHittable) {
            app.navigationBars["Settings"].buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(todayRow.waitForExistence(timeout: 10), app.debugDescription)
        todayRow.tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
    }

    @MainActor
    func testIPhoneKeepsTheTabBar() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        try XCTSkipIf(app.windows.firstMatch.frame.width >= 700, "Regular width shows the sidebar")

        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), app.debugDescription)
        XCTAssertTrue(app.tabBars.buttons["Settings"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["sidebar"].firstMatch.exists)
    }
}
