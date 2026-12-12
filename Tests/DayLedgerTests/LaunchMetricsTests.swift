import BankKit
import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class LaunchMetricsTests: XCTestCase {
    // MARK: The launch signpost

    func testALaunchIsRecordedOnce() {
        let recorder = SignpostRecorder()
        let metrics = recorder.makeReporter()
        let start = Date(timeIntervalSince1970: 1_000)
        metrics.beginLaunch(now: start)
        metrics.beginLaunch(now: start.addingTimeInterval(1))
        XCTAssertTrue(metrics.endLaunch(now: start.addingTimeInterval(0.8)))
        XCTAssertFalse(metrics.endLaunch(now: start.addingTimeInterval(2)), "Today appearing again isn't another launch")

        let launch = recorder.events.filter { $0.signpost.interval == .launch }
        XCTAssertEqual(launch.map(\.phase), [.begin, .end])
        XCTAssertEqual(launch.first?.signpost, launch.last?.signpost)
    }

    func testNothingToEndWithoutALaunch() {
        let recorder = SignpostRecorder()
        XCTAssertFalse(recorder.makeReporter().endLaunch())
        XCTAssertTrue(recorder.events.isEmpty)
    }

    func testASlowLaunchIsLeftUnfinished() {
        let recorder = SignpostRecorder()
        let metrics = recorder.makeReporter()
        let start = Date(timeIntervalSince1970: 1_000)
        metrics.beginLaunch(now: start)
        XCTAssertFalse(metrics.endLaunch(now: start.addingTimeInterval(MetricsReporter.maxLaunchDuration + 1)),
                       "Launched in the background, or waited on onboarding: not a launch time")
        XCTAssertEqual(recorder.count(.end, .launch), 0)
        XCTAssertFalse(metrics.endLaunch(now: start.addingTimeInterval(1)), "And it stays finished")
    }

    // MARK: Today before any sync

    /// A fixed time, so two appearances always fall in the same minute.
    private let now = Date()

    private func makeModel(bank: BankService, repository: TransactionRepository, metrics: MetricsReporter,
                           hidden: @escaping () -> Set<String> = { [] }) -> TodayViewModel {
        let sync = TransactionSyncService(bank: bank, repository: repository, defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        let now = now
        return TodayViewModel(repository: repository, bank: bank, sync: sync, hiddenRegularPayments: hidden, now: { now }, metrics: metrics)
    }

    private func makeRepository() -> TransactionRepository {
        TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
    }

    func testTodayShowsTheCacheBeforeAnySync() throws {
        let repository = makeRepository()
        try repository.apply(MockBankService.sampleTransactions(for: now), refreshedAccountIDs: [])
        let model = makeModel(bank: MockBankService(connected: true), repository: repository, metrics: SignpostRecorder().makeReporter())

        // Straight from init: no onAppear, no refresh.
        XCTAssertTrue(model.hasConnection, "Not \"Connect your bank\" for a frame")
        XCTAssertEqual(model.transactions.count, 4)
        XCTAssertEqual(model.totalSpentMinor, 2_552)
        XCTAssertFalse(model.isRefreshing)
    }

    func testTodayAppearingEndsTheLaunch() async {
        let recorder = SignpostRecorder()
        let metrics = recorder.makeReporter()
        metrics.beginLaunch()
        let model = makeModel(bank: MockBankService(connected: false), repository: makeRepository(), metrics: metrics)
        await model.onAppear()
        await model.onAppear()
        XCTAssertEqual(recorder.count(.begin, .launch), 1)
        XCTAssertEqual(recorder.count(.end, .launch), 1)
    }

    func testAppearingAgainWithNothingChangedSkipsTheReload() async throws {
        let repository = makeRepository()
        var hiddenReads = 0
        let model = makeModel(bank: MockBankService(connected: false), repository: repository,
                              metrics: SignpostRecorder().makeReporter(), hidden: { hiddenReads += 1; return [] })
        await model.onAppear()
        let afterFirst = hiddenReads
        await model.onAppear()
        // Reading the key looks at the hidden payments once; a full reload reads them again.
        XCTAssertEqual(hiddenReads, afterFirst + 1, "Nothing changed: no second reload")

        try repository.apply([MockBankService.sampleTransactions(for: now)[0]], refreshedAccountIDs: [])
        await model.onAppear()
        XCTAssertEqual(model.transactions.count, 1, "A new transaction is picked up")
    }
}
