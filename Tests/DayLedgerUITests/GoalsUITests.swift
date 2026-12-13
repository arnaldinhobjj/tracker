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
        XCTAssertTrue(seeAllGoals.isHittable, screen(app))
        // The button has only just come up from behind the tab bar: bring it clear of the bottom
        // edge before tapping it.
        if seeAllGoals.frame.midY > app.frame.height * 0.7 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(seeAllGoals.isHittable, screen(app))
        seeAllGoals.tap()
        // The empty list offers to add the first goal.
        XCTAssertTrue(app.buttons["addFirstGoal"].waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(app.navigationBars["Savings goals"].exists, screen(app))

        // Create a goal: £300 of £1,200 saved.
        app.buttons["addGoal"].tap()
        let name = app.textFields["goalName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), screen(app))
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
        XCTAssertTrue(row.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(row.label.contains("Holiday"), "Row was \(row.label)")
        XCTAssertTrue(row.label.contains("£300.00 of £1,200.00"), "Row was \(row.label)")

        // Its page: add £50.
        row.tap()
        let addMoney = app.buttons["addMoney"]
        XCTAssertTrue(addMoney.waitForExistence(timeout: 5), screen(app))
        addMoney.tap()
        let amount = app.textFields["addMoneyAmount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5), screen(app))
        amount.tap()
        amount.typeText("50")
        app.buttons["confirmAddMoney"].tap()
        // Wait for the sheet to close before looking at the page under it.
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: amount)
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, screen(app))

        // The ring at the top of the page moves on to the new amount. VoiceOver reads the
        // figures, not the animation.
        let ring = app.descendants(matching: .any)["goalProgress"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 5), screen(app))
        let ringMoved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", "£350.00"), object: ring)
        XCTAssertEqual(XCTWaiter().wait(for: [ringMoved], timeout: 5), .completed, "Ring was \(String(describing: ring.value))")

        let savedFigure = app.descendants(matching: .any)["goalDetailSaved"].firstMatch
        scroll(app, until: savedFigure)
        XCTAssertTrue(savedFigure.waitForExistence(timeout: 5), screen(app))
        let topUp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", "£350.00"), object: savedFigure)
        XCTAssertEqual(XCTWaiter().wait(for: [topUp], timeout: 5), .completed, "Saved was \(savedFigure.label)")

        // Delete it: the button is at the bottom of the page.
        let delete = app.buttons["deleteGoal"]
        scroll(app, until: delete)
        XCTAssertTrue(delete.isHittable, screen(app))
        delete.tap()
        // The confirmation's button has the same title as the page's: pick the one that isn't the page's.
        let confirm = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Delete goal", "deleteGoal")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), screen(app))
        // The confirmation slides up; a tap while it is still moving can land on nothing and
        // leave it open. Wait until it can be tapped, and tap again if it is still there.
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: confirm)
        _ = XCTWaiter().wait(for: [hittable], timeout: 5)
        let addFirstGoal = app.buttons["addFirstGoal"]
        for _ in 0..<2 where confirm.exists && confirm.isHittable {
            confirm.tap()
            if addFirstGoal.waitForExistence(timeout: 3) { break }
        }

        // Back on the list, which is empty again.
        XCTAssertTrue(addFirstGoal.waitForExistence(timeout: 5), screen(app))
        XCTAssertFalse(app.descendants(matching: .any)["goalRow"].firstMatch.exists)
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
