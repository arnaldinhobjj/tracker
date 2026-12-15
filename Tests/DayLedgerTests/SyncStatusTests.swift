import BankKit
import Networking
import SharedModels
import XCTest
@testable import DayLedger

/// "Updated N min ago" and the failed-update banner on Today.
@MainActor
final class SyncStatusTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    private let now = Date(timeIntervalSince1970: 1_797_000_000)
    private let gb = Locale(identifier: "en_GB")

    private func failure(_ error: BankError, connectedDaysAgo: Int = 10, needsReconnect: Bool = false) -> BankConnectionFailure {
        let connectedAt = calendar.date(byAdding: .day, value: -connectedDaysAgo, to: now)!
        return BankConnectionFailure(connection: BankConnection(id: "b", providerName: "Barclays", connectedAt: connectedAt,
                                                                needsReconnect: needsReconnect), error: error)
    }

    // MARK: Freshness

    func testUnderAMinuteIsJustNow() {
        XCTAssertEqual(SyncFreshness.text(lastUpdate: now.addingTimeInterval(-59), now: now, locale: gb), "Updated just now")
        XCTAssertEqual(SyncFreshness.text(lastUpdate: now.addingTimeInterval(5), now: now, locale: gb), "Updated just now",
                       "A clock that moved back a little")
    }

    func testMinutesAndHoursAgo() {
        let minutes = SyncFreshness.text(lastUpdate: now.addingTimeInterval(-5 * 60), now: now, locale: gb)
        XCTAssertTrue(minutes.hasPrefix("Updated 5 min"), minutes)
        XCTAssertTrue(minutes.hasSuffix("ago"), minutes)
        let hours = SyncFreshness.text(lastUpdate: now.addingTimeInterval(-3 * 3600), now: now, locale: gb)
        XCTAssertTrue(hours.hasPrefix("Updated 3 hr"), hours)
    }

    // MARK: Problems

    func testNoFailureNoProblem() {
        XCTAssertNil(SyncProblem.make(failures: [], storageError: nil, now: now, calendar: calendar))
    }

    func testOfflineOffersRetry() throws {
        let problem = try XCTUnwrap(SyncProblem.make(failures: [failure(.network(.offline))], storageError: nil, now: now, calendar: calendar))
        XCTAssertEqual(problem.title, "You're offline")
        XCTAssertEqual(problem.fix, .retry)
    }

    func testTimeoutRateLimitAndBankErrorsNameTheBank() {
        XCTAssertEqual(SyncProblem.make(for: failure(.network(.timedOut)), now: now, calendar: calendar).title, "Couldn't reach Barclays")
        XCTAssertEqual(SyncProblem.make(for: failure(.rateLimited), now: now, calendar: calendar).title, "Barclays is busy")
        let server = SyncProblem.make(for: failure(.network(.http(status: 500, body: nil))), now: now, calendar: calendar)
        XCTAssertEqual(server.title, "Barclays had a problem")
        XCTAssertEqual(server.fix, .retry)
    }

    func testExpiredAccessOffersReconnect() {
        let problem = SyncProblem.make(for: failure(.reconnectRequired(connectionName: "Barclays")), now: now, calendar: calendar)
        XCTAssertEqual(problem.title, "Reconnect Barclays")
        XCTAssertEqual(problem.fix, .reconnect)
        XCTAssertEqual(SyncProblem.make(for: failure(.network(.unauthorized(body: nil))), now: now, calendar: calendar).fix, .reconnect)
        XCTAssertEqual(SyncProblem.make(for: failure(.providerError("x"), needsReconnect: true), now: now, calendar: calendar).fix, .reconnect)
    }

    func testAFailureAfterThe90DaysMeansAccessEnded() {
        XCTAssertEqual(SyncProblem.make(for: failure(.providerError("x"), connectedDaysAgo: 95), now: now, calendar: calendar).fix, .reconnect)
        XCTAssertEqual(SyncProblem.make(for: failure(.providerError("x"), connectedDaysAgo: 80), now: now, calendar: calendar).fix, .retry)
    }

    func testReconnectComesFirstAmongSeveralBanks() throws {
        let problem = try XCTUnwrap(SyncProblem.make(failures: [failure(.network(.offline)), failure(.reconnectRequired(connectionName: nil))],
                                                     storageError: nil, now: now, calendar: calendar))
        XCTAssertEqual(problem.fix, .reconnect)
    }

    func testStorageErrorOffersRetry() throws {
        let problem = try XCTUnwrap(SyncProblem.make(failures: [], storageError: CocoaError(.fileWriteUnknown), now: now, calendar: calendar))
        XCTAssertEqual(problem.title, "Couldn't save new payments")
        XCTAssertEqual(problem.fix, .retry)
    }

    // MARK: UI-test hook

    func testSimulatedFailureNeedsTheMockBank() {
        XCTAssertNil(SyncStatusUITest.simulatedFailure(arguments: [SyncStatusUITest.failureArgument]))
        XCTAssertEqual(SyncStatusUITest.simulatedFailure(arguments: ["-UITestMockData", SyncStatusUITest.failureArgument]), .network(.offline))
        XCTAssertEqual(SyncStatusUITest.simulatedFailure(arguments: ["-UITestMockData", SyncStatusUITest.accessEndedArgument]),
                       .reconnectRequired(connectionName: nil))
        XCTAssertNil(SyncStatusUITest.simulatedFailure(arguments: ["-UITestMockData"]))
    }

    // MARK: Today

    private func makeModel(bank: BankService = MockBankService(connected: true), isSampleData: Bool = false,
                           simulatedFailure: BankError? = nil) -> TodayViewModel {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        let sync = TransactionSyncService(bank: bank, repository: repository, defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        return TodayViewModel(repository: repository, bank: bank, sync: sync, isSampleData: isSampleData, simulatedFailure: simulatedFailure)
    }

    func testASuccessfulUpdateSetsFreshnessAndNoProblem() async {
        let model = makeModel()
        XCTAssertNil(model.lastBankUpdate, "Never updated yet")
        await model.refresh()
        XCTAssertNotNil(model.lastBankUpdate)
        XCTAssertNil(model.syncProblem)
        XCTAssertTrue(model.showsSyncStatus)
    }

    func testAFailedUpdateShowsTheProblemUntilRetryWorks() async {
        let model = makeModel(simulatedFailure: .network(.offline))
        await model.refresh()
        XCTAssertEqual(model.syncProblem?.fix, .retry)
        XCTAssertNil(model.lastBankUpdate, "The failed update doesn't count")

        await model.refresh()
        XCTAssertNotNil(model.syncProblem, "An automatic refresh fails the same way")

        await model.retry()
        XCTAssertNil(model.syncProblem)
        XCTAssertNotNil(model.lastBankUpdate)
    }

    func testAccessEndedKeepsAskingToReconnect() async {
        let model = makeModel(simulatedFailure: .reconnectRequired(connectionName: nil))
        await model.refresh()
        XCTAssertEqual(model.syncProblem?.fix, .reconnect)
        XCTAssertEqual(model.syncProblem?.title, "Reconnect Mock Bank")
        await model.retry()
        XCTAssertEqual(model.syncProblem?.fix, .reconnect)
    }

    func testHiddenInSampleData() {
        XCTAssertFalse(makeModel(isSampleData: true).showsSyncStatus)
    }
}
