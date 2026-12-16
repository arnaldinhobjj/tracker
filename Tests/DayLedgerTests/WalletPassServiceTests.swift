import SharedModels
import XCTest
@testable import DayLedger

/// Settings → Apple Wallet: what the pass shows, its settings, and that nothing is sent without
/// the backend.
@MainActor
final class WalletPassServiceTests: XCTestCase {
    // Keep the container alive for the whole test.
    private lazy var container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
    private lazy var goals = GoalRepository(container: container)
    private let suiteName = "WalletPassServiceTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func makeService() -> WalletPassService {
        WalletPassService(rest: nil, appSettings: AppSettings(defaults: defaults),
                          repository: TransactionRepository(container: container), goals: goals,
                          defaults: defaults, isSampleData: false)
    }

    func testAGoalPassShowsItsProgress() throws {
        let goal = SavingsGoal(id: "trip", name: "Trip", targetMinor: 40_000, savedMinor: 10_000)
        try goals.save(goal)
        let service = makeService()
        XCTAssertEqual(service.content(for: .goal(id: "trip")), WalletPassContent(kind: .goal, percent: 25))
        XCTAssertNil(service.content(for: .goal(id: "gone")))
        XCTAssertEqual(service.goalChoices().map(\.id), ["trip"])
    }

    func testNoBudgetsMeansNothingToShow() {
        XCTAssertNil(makeService().content(for: .budget))
    }

    func testSettingsRoundTrip() {
        let settings = WalletPassSettings(defaults: defaults)
        XCTAssertFalse(settings.isOn, "Off until a pass is added")
        settings.choice = .goal(id: "abc")
        settings.lastSent = WalletPassContent(kind: .goal, percent: 12)
        XCTAssertEqual(settings.choice, .goal(id: "abc"))
        XCTAssertEqual(settings.lastSent, WalletPassContent(kind: .goal, percent: 12))
    }

    func testWithoutTheBackendNothingIsMadeOrSent() async throws {
        try goals.save(SavingsGoal(id: "trip", name: "Trip", targetMinor: 40_000, savedMinor: 10_000))
        let service = makeService()
        XCTAssertFalse(service.canAddPasses)
        do {
            _ = try await service.makePass(for: .goal(id: "trip"))
            XCTFail("No backend, no pass")
        } catch {
            XCTAssertEqual(error as? WalletPassError, .unavailable)
        }
        service.didAddPass(showing: .goal(id: "trip"))
        XCTAssertTrue(service.settings.isOn)
        XCTAssertEqual(service.settings.lastSent?.percent, 25)
        await service.sendUpdate() // No backend: does nothing, and doesn't crash.
        service.stopUpdating()
        XCTAssertFalse(service.settings.isOn)
        XCTAssertNil(service.settings.lastSent)
    }
}
