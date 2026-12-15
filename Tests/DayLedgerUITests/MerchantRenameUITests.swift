import XCTest

/// Renaming a merchant from a payment's page: the new name shows on the page and in the lists,
/// the bank's text stays under On your statement, and search finds the new name.
final class MerchantRenameUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testAMerchantCanBeRenamedAndFoundByItsNewName() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        // Today's Costa Coffee payment (the CI simulator is a small iPhone SE: scroll to it).
        let costa = row("Costa Coffee", in: app)
        scrollTo(costa, in: app)
        XCTAssertTrue(costa.exists, screen(app))
        costa.tap()
        XCTAssertTrue(app.navigationBars["Transaction"].waitForExistence(timeout: 5), screen(app))

        let rename = app.buttons["renameMerchant"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5), screen(app))
        rename.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), screen(app))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20) + "Morning coffee")
        // The alert can list its Save button twice in the tree (button and its label): take the first.
        app.alerts.buttons.matching(NSPredicate(format: "label == 'Save'")).firstMatch.tap()

        let hero = app.descendants(matching: .any)["transactionHero"]
        XCTAssertTrue(hero.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(hero.label.contains("Morning coffee"), "Hero: \(hero.label)")
        // The bank's own text is still on the page.
        // A Form's LabeledContent can read as one element ("On your statement" with the text as
        // its value), so match the label or the value.
        let statement = app.descendants(matching: .any)["statementText"].firstMatch
        scrollTo(statement, in: app)
        XCTAssertTrue(statement.exists, app.debugDescription)
        // The identifier can land on the row or on both of its texts: read them all.
        let statementText = app.descendants(matching: .any).matching(identifier: "statementText")
            .allElementsBoundByIndex.map { $0.label + " " + String(describing: $0.value ?? "") }
            .joined(separator: " | ")
        XCTAssertTrue(statementText.contains("COSTA COFFEE"), "Statement: \(statementText)")

        // Back on Today the row shows the new name.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row("Morning coffee", in: app).waitForExistence(timeout: 5), screen(app))
        XCTAssertFalse(row("Costa Coffee", in: app).exists, screen(app))

        // Search finds it by its new name.
        let allTransactions = app.buttons["allTransactions"]
        scrollTo(allTransactions, in: app)
        allTransactions.tap()
        XCTAssertTrue(app.navigationBars["All transactions"].waitForExistence(timeout: 5), screen(app))
        let search = app.searchFields.firstMatch
        if !search.exists { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(search.waitForExistence(timeout: 5), screen(app))
        search.tap()
        search.typeText("Morning")
        let found = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Morning coffee'")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 5), screen(app))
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
