import XCTest

/// Settings → Appearance: the System / Light / Dark choice.
final class AppearanceUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testLightOrDarkCanBeChosenInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // Low in a long form: slow swipes, so momentum can't carry the row past the small screen.
        let picker = app.segmentedControls["appearancePicker"]
        for _ in 0..<40 where !(picker.exists && picker.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(picker.isHittable, screen(app))

        XCTAssertTrue(picker.buttons["System"].isSelected, "The app follows the system to begin with")
        picker.buttons["Dark"].tap()
        XCTAssertTrue(picker.buttons["Dark"].isSelected, screen(app))
        XCTAssertFalse(picker.buttons["System"].isSelected)

        // Still chosen after going to another tab and back.
        app.tabBars.buttons["Today"].tap()
        app.tabBars.buttons["Settings"].tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(picker.buttons["Dark"].isSelected, screen(app))

        picker.buttons["Light"].tap()
        XCTAssertTrue(picker.buttons["Light"].isSelected, screen(app))
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
