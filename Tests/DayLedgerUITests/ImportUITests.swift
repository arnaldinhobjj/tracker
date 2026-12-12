import XCTest

/// Settings → Export → Import a bank statement. The system file picker can't be driven from a UI
/// test, so this checks the way in; reading and matching files is covered by CSVImportTests.
final class ImportUITests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    @MainActor
    func testTheImportPageOpensFromSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // Low in a long form: slow swipes, so momentum can't carry the row past the small screen.
        let row = app.descendants(matching: .any).matching(identifier: "importStatement").firstMatch
        for _ in 0..<40 where !(row.exists && row.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(row.isHittable, screen(app))
        row.tap()

        XCTAssertTrue(app.buttons["importChooseFile"].waitForExistence(timeout: 5), screen(app))
    }

    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
