import XCTest

/// The round-ups idea on a goal's page: with sample data, last month's payments round up to a
/// figure the page offers to add to the goal, and once added it says so.
final class RoundUpsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLastMonthsRoundUpsCanBeAddedToAGoal() {
        let app = XCUIApplication()
        app.launchArguments = ["-sampleData.active", "YES"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let insights = app.tabBars.buttons["Insights"]
        for _ in 0..<3 where !app.staticTexts["monthTotal"].exists {
            insights.tap() // A second tap if a tip's popover took the first.
            _ = app.staticTexts["monthTotal"].waitForExistence(timeout: 3)
        }
        XCTAssertTrue(app.staticTexts["monthTotal"].waitForExistence(timeout: 5))

        let seeAllGoals = app.buttons["seeAll.goals"]
        scroll(app, until: seeAllGoals, maxSwipes: 16, velocity: .slow)
        if seeAllGoals.frame.midY > app.frame.height * 0.7 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)))
        }
        XCTAssertTrue(seeAllGoals.isHittable, screen(app))
        seeAllGoals.tap()

        let row = app.descendants(matching: .any)["goalRow"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), screen(app))
        row.tap()

        let total = app.descendants(matching: .any)["roundUpsTotal"].firstMatch
        scroll(app, until: total)
        XCTAssertTrue(total.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(total.label.contains("£"), "Round-ups were \(total.label)")

        let add = app.buttons["addRoundUps"]
        scroll(app, until: add)
        XCTAssertTrue(add.isHittable, screen(app))
        add.tap()
        XCTAssertTrue(app.descendants(matching: .any)["roundUpsAdded"].firstMatch.waitForExistence(timeout: 5), screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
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
