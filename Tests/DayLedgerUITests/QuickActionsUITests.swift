import XCTest

/// Home Screen quick actions (tapped here through a launch argument, as XCUITest can't press the
/// Home Screen icon reliably) and the app icon picker in Settings.
final class QuickActionsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(quickAction: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestQuickAction", quickAction]
        app.launch()
        return app
    }

    @MainActor
    func testSearchOpensTheTransactionsWithTheSearchField() {
        let app = launch(quickAction: "search")
        XCTAssertTrue(app.buttons["quickActionDone"].waitForExistence(timeout: 15), screen(app))
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 5), screen(app))

        app.buttons["quickActionDone"].tap()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 5), "Search closes onto Today. \(screen(app))")
    }

    @MainActor
    func testAddToAGoalWithoutGoalsOffersToCreateOne() {
        let app = launch(quickAction: "addToGoal")
        XCTAssertTrue(app.buttons["quickActionDone"].waitForExistence(timeout: 15), screen(app))
        XCTAssertTrue(app.buttons["addFirstGoal"].waitForExistence(timeout: 5), screen(app))
    }

    @MainActor
    func testTodayOpensToday() {
        let app = launch(quickAction: "today")
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15), screen(app))
        XCTAssertFalse(app.buttons["quickActionDone"].exists, "Today needs no sheet")
    }

    @MainActor
    func testTheAppIconCanBeChosenInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // Low in a long form: slow swipes, so momentum can't carry the row past the small screen.
        let row = app.descendants(matching: .any).matching(identifier: "appIconRow").firstMatch
        for _ in 0..<40 where !(row.exists && row.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.isHittable, screen(app))
        row.tap()

        let standard = app.buttons["appIcon.standard"]
        XCTAssertTrue(standard.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(standard.isSelected, "The standard icon is in use to begin with")
        for name in ["midnight", "mint", "sunrise"] {
            XCTAssertTrue(app.buttons["appIcon.\(name)"].exists, "\(name) is missing. \(screen(app))")
        }
        XCTAssertTrue(app.navigationBars["App icon"].exists)
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
