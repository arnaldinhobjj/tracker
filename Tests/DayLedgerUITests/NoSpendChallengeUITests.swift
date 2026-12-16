import XCTest

/// Today: start a seven-day no-spend challenge, see its progress, and end it.
final class NoSpendChallengeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAChallengeCanBeStartedAndEnded() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let start = app.descendants(matching: .any).matching(identifier: "startChallenge").firstMatch
        scrollTo(start, in: app)
        XCTAssertTrue(start.exists, screen(app))
        start.tap()
        let week = app.buttons["challengeWeek"]
        XCTAssertTrue(week.waitForExistence(timeout: 5), screen(app))
        week.tap()

        // Sample data has payments today, so the challenge that starts today is broken at once,
        // or running if today's sample payments don't count: either way it shows its state.
        let status = app.descendants(matching: .any).matching(identifier: "challengeStatus").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5), screen(app))

        let end = app.buttons["endChallenge"]
        scrollTo(end, in: app)
        XCTAssertTrue(end.exists, screen(app))
        end.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5), screen(app))
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
    }

    /// The identifiers on screen, for a failure message (CI logs keep only its first line).
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.descendants(matching: .any).allElementsBoundByIndex.prefix(60)
            .compactMap { $0.identifier.isEmpty ? nil : $0.identifier }.joined(separator: ",")
    }
}
