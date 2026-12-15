import XCTest

/// Tags from notes: a #word typed into a payment's note shows up under the history's Tag chip,
/// the chip filters All transactions by it, and the Tags page lists it.
final class TransactionTagsUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testATagInANoteFiltersTheHistory() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // Tag today's Costa Coffee payment (the CI simulator is a small iPhone SE: scroll to it).
        let costa = row("Costa Coffee", in: app)
        scrollTo(costa, in: app)
        XCTAssertTrue(costa.exists, screen(app))
        costa.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), screen(app))
        // A vertical text field can show up as a text view: match either.
        let note = app.descendants(matching: .any)["transactionNote"].firstMatch
        scrollTo(note, in: app)
        XCTAssertTrue(note.exists, app.debugDescription)
        note.tap()
        note.typeText("Flat white #Work")
        // The note is saved when the page closes.
        app.navigationBars["Transaction"].buttons.firstMatch.tap()

        let allTransactions = app.buttons["allTransactions"]
        scrollTo(allTransactions, in: app)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5), app.debugDescription)

        // The Tag chip is the last of the chips: on a small screen, slide the row along to it.
        let tagChip = app.descendants(matching: .any)["tagFilter"].firstMatch
        XCTAssertTrue(tagChip.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<3 where !tagChip.isHittable {
            app.descendants(matching: .any)["categoryFilter"].firstMatch.swipeLeft()
        }
        tagChip.tap()
        // Typed as "#Work", listed as "#work": tags ignore case.
        let work = app.buttons.matching(NSPredicate(format: "label CONTAINS '#work'")).firstMatch
        XCTAssertTrue(work.waitForExistence(timeout: 5), app.debugDescription)
        work.tap()

        XCTAssertTrue(app.buttons["clearFilters"].waitForExistence(timeout: 5), app.debugDescription)
        let costaInHistory = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Costa Coffee'")).firstMatch
        XCTAssertTrue(costaInHistory.waitForExistence(timeout: 5), app.debugDescription)
        let rows = app.descendants(matching: .any).matching(identifier: "historyRow").allElementsBoundByIndex
        XCTAssertEqual(rows.count, 1, "Only the tagged payment: \(rows.map(\.label))")

        // The Tags page lists the tag; tapping it keeps the history filtered by it.
        for _ in 0..<3 where !tagChip.isHittable {
            app.descendants(matching: .any)["categoryFilter"].firstMatch.swipeLeft()
        }
        tagChip.tap()
        let allTags = app.buttons.matching(NSPredicate(format: "identifier == 'allTags' OR label BEGINSWITH 'All tags'")).firstMatch
        XCTAssertTrue(allTags.waitForExistence(timeout: 5), app.debugDescription)
        allTags.tap()
        XCTAssertTrue(app.navigationBars["Tags"].waitForExistence(timeout: 5), app.debugDescription)
        let tagRow = app.descendants(matching: .any).matching(identifier: "tagRow")
            .matching(NSPredicate(format: "label CONTAINS 'work'")).firstMatch
        XCTAssertTrue(tagRow.waitForExistence(timeout: 5), app.debugDescription)
        tagRow.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.buttons["clearFilters"].exists, app.debugDescription)
    }

    @MainActor
    private func row(_ merchant: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "transactionRow")
            .matching(NSPredicate(format: "label CONTAINS %@", merchant)).firstMatch
    }

    @MainActor
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<10 where !(element.exists && element.isHittable) {
            app.swipeUp(velocity: .slow)
        }
    }

    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        let rows = app.descendants(matching: .any).matching(identifier: "transactionRow").allElementsBoundByIndex
            .map(\.label).joined(separator: " | ")
        return "Rows: \(rows)"
    }
}
