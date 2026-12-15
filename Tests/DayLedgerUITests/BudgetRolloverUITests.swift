import XCTest

/// The "Roll over" switch in the budget editor. What rolls over is covered by BudgetRolloverTests:
/// the UI-test bank has a single day of payments, so there's no last month to carry.
final class BudgetRolloverUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testRollOverIsOfferedForABudgetAndKeptOnSave() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestBudgets", "-UITestOpenItem", "budget:coffee"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Budgets"].waitForExistence(timeout: 15), app.debugDescription)

        app.buttons["editBudgetsAll"].tap()
        let coffee = app.switches["rollover.coffee"]
        // The editor's list is lazy: scroll until the coffee row is there.
        for _ in 0..<4 where !coffee.waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertTrue(coffee.exists, app.debugDescription)
        XCTAssertEqual(coffee.value as? String, "0", "Off by default")
        // A category without a budget has nothing to roll over.
        XCTAssertFalse(app.switches["rollover.shopping"].exists)

        // The switch itself, at the row's trailing edge (a tap on the label may not flip it).
        coffee.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        XCTAssertEqual(coffee.value as? String, "1")
        app.buttons["saveBudgets"].tap()

        XCTAssertTrue(app.buttons["editBudgetsAll"].waitForExistence(timeout: 5), app.debugDescription)
        app.buttons["editBudgetsAll"].tap()
        for _ in 0..<4 where !app.switches["rollover.coffee"].waitForExistence(timeout: 2) { app.swipeUp() }
        XCTAssertEqual(app.switches["rollover.coffee"].value as? String, "1", "Kept after saving")
    }
}
