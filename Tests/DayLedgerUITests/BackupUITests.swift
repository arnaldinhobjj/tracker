import XCTest

/// Settings → Backup offers to save a backup and to restore one.
final class BackupUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSettingsOffersBackupAndRestore() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()

        let save = app.buttons["saveBackup"]
        for _ in 0..<30 where !(save.exists && save.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(save.exists)
        XCTAssertTrue(app.buttons["restoreBackup"].exists)
    }
}
