@testable import DayLedger
import SharedModels
import XCTest

@MainActor
final class OpenTodayIntentTests: XCTestCase {
    func testTheControlsIntentOpensTheApp() {
        XCTAssertTrue(OpenTodayIntent.openAppWhenRun)
    }

    func testPerformingTheIntentAsksForTheTodayTab() async throws {
        defer { AppNavigation.shared.requestedTab = nil }
        AppNavigation.shared.requestedTab = .insights
        _ = try await OpenTodayIntent().perform()
        XCTAssertEqual(AppNavigation.shared.requestedTab, .today)
    }

    func testTheRouteAsksForTheTodayTab() {
        defer { AppNavigation.shared.requestedTab = nil }
        AppNavigation.shared.requestedTab = .settings
        OpenTodayRoute.open()
        XCTAssertEqual(AppNavigation.shared.requestedTab, .today)
    }
}
