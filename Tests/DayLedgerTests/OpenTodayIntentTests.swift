@testable import DayLedger
import SharedModels
import XCTest

@MainActor
final class OpenTodayIntentTests: XCTestCase {
    override func tearDown() async throws {
        AppNavigation.shared.requestedTab = nil
        try await super.tearDown()
    }

    func testTheControlsIntentOpensTheApp() {
        XCTAssertTrue(OpenTodayIntent.openAppWhenRun)
    }

    func testPerformingTheIntentAsksForTheTodayTab() async throws {
        AppNavigation.shared.requestedTab = .insights
        _ = try await OpenTodayIntent().perform()
        XCTAssertEqual(AppNavigation.shared.requestedTab, .today)
    }

    func testTheRouteAsksForTheTodayTab() {
        AppNavigation.shared.requestedTab = .settings
        OpenTodayRoute.open()
        XCTAssertEqual(AppNavigation.shared.requestedTab, .today)
    }
}
