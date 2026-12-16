import XCTest

/// Today → Pin categories: pin one, and its bar shows on Today.
final class PinnedCategoriesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testPinACategory() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData", "-UITestBudgets"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        let pin = app.buttons["pinCategories"]
        for _ in 0..<6 where !(pin.exists && pin.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(pin.waitForExistence(timeout: 5), screen(app))
        pin.tap()

        let groceries = app.buttons["pin.groceries"]
        XCTAssertTrue(groceries.waitForExistence(timeout: 5), screen(app))
        groceries.tap()
        app.buttons["pinnedDone"].tap()

        let row = app.descendants(matching: .any).matching(identifier: "pinnedCategory").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(row.label.contains("Groceries"), screen(app))
        XCTAssertTrue(app.buttons["editPinnedCategories"].exists, screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
