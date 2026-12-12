import XCTest

/// Your own categories: made in Settings → Categories, renamed, chosen on a transaction's page and
/// deleted.
final class CategoriesUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testACategoryCanBeMadeRenamedUsedAndDeleted() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // Settings → Categories → Your categories, in the middle of a long form. Slow swipes, so
        // the row isn't carried past the screen, and wait for the list to stand still.
        app.tabBars.buttons["Settings"].tap()
        let yourCategories = app.buttons["yourCategories"]
        scroll(app, until: yourCategories, maxSwipes: 40, velocity: .slow)
        waitUntilStill(yourCategories)
        XCTAssertTrue(yourCategories.isHittable, app.debugDescription)
        yourCategories.tap()
        XCTAssertTrue(app.navigationBars["Your categories"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts["noCustomCategories"].exists, app.debugDescription)

        // Make "Pets" with the paw icon.
        app.buttons["addCustomCategory"].tap()
        let name = app.textFields["customCategoryName"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        name.tap()
        name.typeText("Pets")
        app.buttons["categoryIcon.pawprint"].tap()
        app.buttons["saveCustomCategory"].tap()
        let pets = app.buttons.matching(identifier: "customCategory").firstMatch
        XCTAssertTrue(pets.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(pets.label.contains("Pets"), pets.label)

        // A built-in category's name can't be used again.
        app.buttons["addCustomCategory"].tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        name.tap()
        name.typeText("Coffee")
        XCTAssertTrue(app.staticTexts["customCategoryNameTaken"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["saveCustomCategory"].isEnabled)
        app.buttons["Cancel"].tap()

        // Rename it to "Dog".
        XCTAssertTrue(pets.waitForExistence(timeout: 5), app.debugDescription)
        pets.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
        name.tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "Dog")
        app.buttons["saveCustomCategory"].tap()
        XCTAssertTrue(wait(for: pets, labelContains: "Dog"), pets.label)

        // Choose it on a transaction's page.
        app.tabBars.buttons["Today"].tap()
        let allTransactions = app.buttons["allTransactions"]
        scroll(app, until: allTransactions)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5), app.debugDescription)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'PureGym'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), app.debugDescription)
        let dog = app.buttons.matching(identifier: "categoryChip").matching(NSPredicate(format: "label == 'Dog'")).firstMatch
        XCTAssertTrue(dog.waitForExistence(timeout: 5), app.debugDescription)
        scroll(app, until: dog)
        dog.tap()
        let current = app.descendants(matching: .any)["transactionCategory"].firstMatch
        XCTAssertTrue(wait(for: current, labelContains: "Dog"), current.label)

        // Delete it: the list is empty again.
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(pets.waitForExistence(timeout: 5), app.debugDescription)
        // Swipe only once the row is on screen and still: a swipe on a list that is still
        // settling after the tab switch can scroll it instead of opening the row's actions.
        scroll(app, until: pets)
        waitUntilStill(pets)
        let swipeDelete = app.buttons["Delete"].firstMatch
        for _ in 0..<3 where !swipeDelete.exists {
            pets.swipeLeft()
            if swipeDelete.waitForExistence(timeout: 2) { break }
            waitUntilStill(pets)
        }
        XCTAssertTrue(swipeDelete.waitForExistence(timeout: 5), oneLine(app))
        swipeDelete.tap()
        let confirm = app.sheets.buttons["Delete"].firstMatch.exists
            ? app.sheets.buttons["Delete"].firstMatch
            : app.buttons["confirmDeleteCategory"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
        XCTAssertTrue(app.staticTexts["noCustomCategories"].waitForExistence(timeout: 5), app.debugDescription)
    }

    /// Waits until the element's label contains `text`.
    @MainActor
    private func wait(for element: XCUIElement, labelContains text: String, timeout: TimeInterval = 5) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// The screen's elements on one line: the CI log keeps only the line with "error:".
    @MainActor
    private func oneLine(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }

    /// Waits until the element stops moving (a list scrolling under its own momentum).
    @MainActor
    private func waitUntilStill(_ element: XCUIElement, timeout: TimeInterval = 3) {
        var last = element.frame
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            Thread.sleep(forTimeInterval: 0.3)
            let now = element.frame
            if now == last { return }
            last = now
        }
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
