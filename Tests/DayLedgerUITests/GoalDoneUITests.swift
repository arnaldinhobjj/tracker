import XCTest

/// A goal that reaches its target: its page says so and offers "Mark as done", which moves it to
/// the list's Completed section; "Move back to goals" undoes it.
final class GoalDoneUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAReachedGoalCanBeMarkedAsDoneAndMovedBack() {
        let app = XCUIApplication()
        // The sparkles don't take taps, so they can't get in the way.
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))
        let seeAllGoals = app.buttons["seeAll.goals"]
        scroll(app, until: seeAllGoals, maxSwipes: 16, velocity: .slow)
        if seeAllGoals.frame.midY > app.frame.height * 0.7 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(seeAllGoals.isHittable, screen(app))
        seeAllGoals.tap()
        XCTAssertTrue(app.buttons["addFirstGoal"].waitForExistence(timeout: 5), screen(app))

        // A goal £50 short of its £100 target.
        app.buttons["addGoal"].tap()
        let name = app.textFields["goalName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), screen(app))
        name.tap()
        name.typeText("Bike")
        let target = app.textFields["goalTarget"]
        target.tap()
        target.typeText("100")
        let saved = app.textFields["goalSaved"]
        saved.tap()
        saved.typeText("50")
        app.buttons["saveGoal"].tap()

        let row = app.descendants(matching: .any)["goalRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), screen(app))
        row.tap()
        XCTAssertFalse(app.buttons["markGoalDone"].exists, "Not reached yet")

        // Add the last £50.
        let addMoney = app.buttons["addMoney"]
        XCTAssertTrue(addMoney.waitForExistence(timeout: 5), screen(app))
        addMoney.tap()
        let amount = app.textFields["addMoneyAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), screen(app))
        amount.tap()
        amount.typeText("50")
        app.buttons["confirmAddMoney"].tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: amount)
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, screen(app))

        // The page celebrates and offers to mark it as done.
        let markDone = app.buttons["markGoalDone"]
        XCTAssertTrue(markDone.waitForExistence(timeout: 5), screen(app))
        markDone.tap()

        let status = app.descendants(matching: .any)["goalStatus"].firstMatch
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "Done on"), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [done], timeout: 5), .completed, "Status was \(status.label)")
        XCTAssertFalse(markDone.exists, screen(app))
        XCTAssertFalse(app.buttons["addMoney"].exists, "A done goal takes no more money")

        // Back on the list it is under Completed, and nothing is left being saved for.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        // Found by what it says: the row's own GoalRow carries an identifier too.
        let completedRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Bike", "Done on")).firstMatch
        XCTAssertTrue(completedRow.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(completedRow.label.contains("Done on"), "Row was \(completedRow.label)")
        XCTAssertTrue(app.buttons["addNextGoal"].exists, screen(app))

        // Its page can move it back.
        completedRow.tap()
        let moveBack = app.buttons["moveGoalBack"]
        scroll(app, until: moveBack)
        XCTAssertTrue(moveBack.isHittable, screen(app))
        moveBack.tap()
        XCTAssertTrue(app.buttons["markGoalDone"].waitForExistence(timeout: 5), screen(app))
    }

    /// The screen's elements on one line, so the CI log (which keeps only the line with "error:")
    /// shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }

    /// Lists render lazily, so off-screen rows don't exist until scrolled to (small simulators).
    @MainActor
    private func scroll(_ app: XCUIApplication, until element: XCUIElement, maxSwipes: Int = 8,
                        velocity: XCUIGestureVelocity = .default) {
        for _ in 0..<maxSwipes where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: velocity)
        }
    }
}
