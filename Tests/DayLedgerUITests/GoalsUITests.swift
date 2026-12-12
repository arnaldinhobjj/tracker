import XCTest

/// Savings goals: the Goals card in Insights opens the list, where a goal is created, topped up
/// and deleted.
final class GoalsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAGoalCanBeCreatedToppedUpAndDeleted() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        // The Goals card is below the first cards: scroll until the list has rendered its button.
        // Slow swipes: a fast one's momentum can carry the button past the screen between checks.
        let seeAllGoals = app.buttons["seeAll.goals"]
        scroll(app, until: seeAllGoals, maxSwipes: 16, velocity: .slow)
        XCTAssertTrue(seeAllGoals.isHittable, app.debugDescription)
        seeAllGoals.tap()
        XCTAssertTrue(app.navigationBars["Savings goals"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["addFirstGoal"].waitForExistence(timeout: 5), app.debugDescription)

        // Create a goal: £300 of £1,200 saved.
        app.buttons["addGoal"].tap()
        let name = app.textFields["goalName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["saveGoal"].isEnabled, "An empty form can't be saved")
        name.tap()
        name.typeText("Holiday")
        let target = app.textFields["goalTarget"]
        target.tap()
        target.typeText("1200")
        let saved = app.textFields["goalSaved"]
        saved.tap()
        saved.typeText("300")
        app.buttons["saveGoal"].tap()

        let row = app.descendants(matching: .any)["goalRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(row.label.contains("Holiday"), "Row was \(row.label)")
        XCTAssertTrue(row.label.contains("£300.00 of £1,200.00"), "Row was \(row.label)")

        // Its page: add £50.
        row.tap()
        let addMoney = app.buttons["addMoney"]
        XCTAssertTrue(addMoney.waitForExistence(timeout: 5), app.debugDescription)
        addMoney.tap()
        let amount = app.textFields["addMoneyAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), app.debugDescription)
        amount.tap()
        amount.typeText("50")
        app.buttons["confirmAddMoney"].tap()
        // Wait for the sheet to close before looking at the page under it.
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: amount)
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, app.debugDescription)

        let savedFigure = app.descendants(matching: .any)["goalDetailSaved"].firstMatch
        scroll(app, until: savedFigure)
        XCTAssertTrue(savedFigure.waitForExistence(timeout: 5), app.debugDescription)
        let topUp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "£350.00"), object: savedFigure)
        XCTAssertEqual(XCTWaiter().wait(for: [topUp], timeout: 5), .completed, "Saved was \(savedFigure.label)")

        // Delete it: the button is at the bottom of the page.
        let delete = app.buttons["deleteGoal"]
        scroll(app, until: delete)
        XCTAssertTrue(delete.isHittable, app.debugDescription)
        delete.tap()
        // The confirmation's button has the same title as the page's: pick the one that isn't the page's.
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Delete goal", "deleteGoal")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()

        // Back on the list, which is empty again.
        XCTAssertTrue(app.buttons["addFirstGoal"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.descendants(matching: .any)["goalRow"].firstMatch.exists)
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
