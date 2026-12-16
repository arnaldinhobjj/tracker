import XCTest

/// Settings → Apple Wallet: the section is there, with the choice of what the pass shows. UI tests
/// have no backend, so it says passes aren't available instead of offering the button.
final class WalletPassUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testWalletSectionIsInSettings() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMockData"]
        app.launch()
        XCTAssertTrue(app.staticTexts["todayTotal"].waitForExistence(timeout: 15))

        app.tabBars.buttons["Settings"].tap()
        // Near the end of a long form: slow swipes, so momentum can't carry the row past the small screen.
        let unavailable = app.staticTexts["walletPass.unavailable"]
        for _ in 0..<40 where !(unavailable.exists && unavailable.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(unavailable.waitForExistence(timeout: 5), screen(app))
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "walletPass.choice").firstMatch.exists, screen(app))
        XCTAssertFalse(app.buttons["walletPass.add"].exists, "No backend in UI tests, so no Add to Apple Wallet button")
    }

    /// The screen's elements on one line, so the CI log shows what was on screen when a check failed.
    @MainActor
    private func screen(_ app: XCUIApplication) -> String {
        app.debugDescription.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ¦ ")
    }
}
