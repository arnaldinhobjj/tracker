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
        // A collapsed split view can open on the chosen section rather than the list of sections:
        // then its back button leads to the sidebar.
        if !settingsRow.waitForExistence(timeout: 15) {
            let back = app.navigationBars.buttons["DayLedger"].firstMatch
            if back.exists { back.tap() }
        }
        XCTAssertTrue(settingsRow.waitForExistence(timeout: 5), Self.summary(app))
        for section in ["today", "insights", "places", "suggest"] {
            XCTAssertTrue(app.descendants(matching: .any)["sidebar.\(section)"].firstMatch.exists, section)
        }
        // The sidebar replaces the tab bar.
        XCTAssertFalse(app.tabBars.firstMatch.exists, app.debugDescription)

        settingsRow.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 10), Self.summary(app))

        // Back to the sections (iPhone: the stack's back button; iPad: the sidebar stays beside).
        let todayRow = app.descendants(matching: .any)["sidebar.today"].firstMatch
        if !(todayRow.exists && todayRow.isHittable) {
            app.navigationBars["Settings"].buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(todayRow.waitForExistence(timeout: 10), Self.summary(app))
        todayRow.tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), Self.summary(app))
    }

    /// One line naming the elements that carry an identifier or a label, since CI logs keep only
    /// an assertion's first line.
    @MainActor
    private static func summary(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex
            .filter { !$0.identifier.isEmpty || !$0.label.isEmpty }
            .map { "\($0.elementType.rawValue):\($0.identifier)/\($0.label.prefix(30))" }
            .joined(separator: " | ")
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
