import XCTest

/// Today's eye button: amounts show as "••••" on Today and in Insights, and come back.
final class HideAmountsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTheEyeButtonHidesAndShowsAmounts() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()

        let total = app.staticTexts["todayTotal"]
        XCTAssertTrue(total.waitForExistence(timeout: 15), screen(app))
        XCTAssertTrue(spokenValue(total).contains("£"), "Amounts show to begin with: \(spokenValue(total))")

        let eye = app.buttons["hideAmounts"]
        XCTAssertTrue(eye.waitForExistence(timeout: 5), screen(app))
        XCTAssertEqual(eye.label, "Hide amounts")
        eye.tap()

        XCTAssertTrue(waitFor(total, toRead: "Hidden amount"), "Today's total: \(spokenValue(total))")
        XCTAssertEqual(eye.label, "Show amounts")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '£'")).firstMatch.exists,
                       "No amount left on Today: \(screen(app))")

        // Insights follows the same switch.
        let monthTotal = app.staticTexts["monthTotal"]
        for _ in 0..<3 where !monthTotal.exists {
            app.tabBars.buttons["Insights"].tap() // A second tap if a tip's popover took the first.
            _ = monthTotal.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(monthTotal.exists, screen(app))
        XCTAssertTrue(waitFor(monthTotal, toRead: "Hidden amount"), "This month's total: \(spokenValue(monthTotal))")

        // And it all comes back.
        app.tabBars.buttons["Today"].tap()
        XCTAssertTrue(eye.waitForExistence(timeout: 5), screen(app))
        eye.tap()
        XCTAssertTrue(waitFor(total, where: { $0.contains("£") }), "Today's total: \(spokenValue(total))")
        XCTAssertEqual(eye.label, "Hide amounts")
    }

    /// What VoiceOver reads after the label: the amount, or "Hidden amount".
    @MainActor
    private func spokenValue(_ element: XCUIElement) -> String {
        (element.value as? String) ?? ""
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, toRead expected: String) -> Bool {
        waitFor(element, where: { $0 == expected })
    }

    @MainActor
    private func waitFor(_ element: XCUIElement, where check: (String) -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if check(spokenValue(element)) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return check(spokenValue(element))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
