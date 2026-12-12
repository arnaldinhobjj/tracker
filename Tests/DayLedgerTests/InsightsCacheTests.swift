import BankKit
import SharedModels
import XCTest
@testable import DayLedger

/// Collects the signposts a `MetricsReporter` would send to MetricKit.
final class SignpostRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [(MetricsReporter.Phase, MetricsReporter.Signpost)] = []

    var events: [(phase: MetricsReporter.Phase, signpost: MetricsReporter.Signpost)] {
        lock.withLock { recorded.map { (phase: $0.0, signpost: $0.1) } }
    }

    func count(_ phase: MetricsReporter.Phase, _ interval: MetricsReporter.Interval) -> Int {
        events.filter { $0.phase == phase && $0.signpost.interval == interval }.count
    }

    func makeReporter() -> MetricsReporter {
        MetricsReporter(directory: nil) { [self] phase, signpost in
            lock.withLock { recorded.append((phase, signpost)) }
        }
    }
}

@MainActor
final class InsightsCacheTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .groceries) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: .debit,
                        bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true, isPending: false)
    }

    private func makeRepository() throws -> TransactionRepository {
        let repository = TransactionRepository(container: PersistenceController.makeContainer(appGroupID: "", inMemory: true))
        try repository.apply([
            tx("feb1", 3_000, date(2, 2)),
            tx("feb2", 5_000, date(2, 20), .shopping),
            tx("mar1", 1_000, date(3, 1)),
            tx("mar2", 2_500, date(3, 3), .eatingOut),
        ], refreshedAccountIDs: [])
        return repository
    }

    private func makeSettings() -> AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
    }

    private func key(month: Int, count: Int, hour: Int = 12) -> InsightsCacheKey {
        let monthInterval = SpendingInsights.month(containing: date(month, 1), calendar: calendar)
        return InsightsCacheKey(month: monthInterval, data: TransactionDataVersion(count: count, latestUpdate: nil),
                                now: date(3, 4, hour), calendar: calendar, budgets: [:], hiddenRegularPayments: [],
                                largePaymentThresholdMinor: 10_000, customCategoryIDs: [])
    }

    // MARK: The cache

    func testTheCacheKeepsRecentMonthsForTheSameData() {
        let cache = InsightsCache(capacity: 2)
        cache.store(.empty, for: key(month: 3, count: 1))
        cache.store(.empty, for: key(month: 2, count: 1))
        XCTAssertNotNil(cache.snapshot(for: key(month: 3, count: 1)), "March was used last…")
        cache.store(.empty, for: key(month: 1, count: 1))
        XCTAssertNil(cache.snapshot(for: key(month: 2, count: 1)), "…so February went to make room")
        XCTAssertNotNil(cache.snapshot(for: key(month: 3, count: 1)))
        XCTAssertNotNil(cache.snapshot(for: key(month: 1, count: 1)))
    }

    func testNewDataDropsEveryOlderResult() {
        let cache = InsightsCache()
        cache.store(.empty, for: key(month: 3, count: 1))
        cache.store(.empty, for: key(month: 2, count: 1))
        cache.store(.empty, for: key(month: 3, count: 2))
        XCTAssertEqual(cache.count, 1)
        XCTAssertNil(cache.snapshot(for: key(month: 2, count: 1)))
    }

    func testTheKeyMovesOnWithTheHour() {
        XCTAssertEqual(key(month: 3, count: 1, hour: 12), key(month: 3, count: 1, hour: 12))
        XCTAssertNotEqual(key(month: 3, count: 1, hour: 12), key(month: 3, count: 1, hour: 13))
    }

    func testOneFetchCoversEveryRangeInsightsReads() {
        let now = date(3, 4, 18)
        let ranges = InsightsRanges(month: SpendingInsights.month(containing: now, calendar: calendar), now: now, calendar: calendar)
        let window = ranges.window
        let all = [ranges.month, ranges.previousMonth, ranges.trend, ranges.recurring, ranges.yearlyRenewals]
            + [ranges.sameMonthLastYear, ranges.newMerchantHistory, ranges.payday, ranges.fortnight, ranges.paydayHistory,
               ranges.weekdays].compactMap { $0 }
        for range in all {
            XCTAssertLessThanOrEqual(window.start, range.start)
            XCTAssertGreaterThanOrEqual(window.end, range.end)
        }
    }

    // MARK: The model

    func testOffTheMainThreadGivesTheSameNumbers() async throws {
        let repository = try makeRepository()
        let settings = makeSettings()
        let inline = InsightsViewModel(repository: repository, settings: settings, calendar: calendar, now: { self.date(3, 4, 18) },
                                       metrics: SignpostRecorder().makeReporter(), computesOffMain: false)
        inline.reload()
        let background = InsightsViewModel(repository: repository, settings: settings, calendar: calendar,
                                           now: { self.date(3, 4, 18) }, metrics: SignpostRecorder().makeReporter())
        background.reload()
        XCTAssertTrue(background.isLoading)
        await background.waitForReload()

        XCTAssertFalse(background.isLoading)
        XCTAssertEqual(background.totalMinor, 3_500)
        XCTAssertEqual(background.totalMinor, inline.totalMinor)
        XCTAssertEqual(background.previousTotalMinor, inline.previousTotalMinor)
        XCTAssertEqual(background.byCategory, inline.byCategory)
        XCTAssertEqual(background.daily, inline.daily)
        XCTAssertEqual(background.trend, inline.trend)
    }

    func testReloadingWithNothingChangedComesFromTheCache() async throws {
        let recorder = SignpostRecorder()
        let model = InsightsViewModel(repository: try makeRepository(), settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: recorder.makeReporter())
        model.reload()
        await model.waitForReload()
        model.reload()
        XCTAssertFalse(model.isLoading, "Shown at once")
        XCTAssertEqual(model.totalMinor, 3_500)
        XCTAssertEqual(recorder.count(.begin, .insightsLoad), 1)
        XCTAssertEqual(recorder.count(.end, .insightsLoad), 1)
        XCTAssertEqual(recorder.count(.event, .insightsCacheHit), 1)
    }

    func testEachLoadIsOneSignpostInterval() async throws {
        let recorder = SignpostRecorder()
        let model = InsightsViewModel(repository: try makeRepository(), settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: recorder.makeReporter())
        model.reload()
        await model.waitForReload()
        let loads = recorder.events.filter { $0.signpost.interval == .insightsLoad }
        XCTAssertEqual(loads.map(\.phase), [.begin, .end])
        XCTAssertEqual(loads.first?.signpost, loads.last?.signpost, "Begin and end share an id")
    }

    func testGoingBackToAMonthComesFromTheCache() throws {
        let recorder = SignpostRecorder()
        let model = InsightsViewModel(repository: try makeRepository(), settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: recorder.makeReporter(), computesOffMain: false)
        model.reload()
        model.showPreviousMonth()
        XCTAssertEqual(model.totalMinor, 8_000)
        model.showNextMonth()
        XCTAssertEqual(model.totalMinor, 3_500)
        XCTAssertEqual(recorder.count(.begin, .insightsLoad), 2, "March and February worked out once each")
        XCTAssertEqual(recorder.count(.event, .insightsCacheHit), 1)
    }

    func testANewTransactionIsShownOnTheNextReload() throws {
        let repository = try makeRepository()
        let model = InsightsViewModel(repository: repository, settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: SignpostRecorder().makeReporter(), computesOffMain: false)
        model.reload()
        try repository.apply([tx("mar3", 400, date(3, 4, 8), .coffee)], refreshedAccountIDs: [])
        model.reload()
        XCTAssertEqual(model.totalMinor, 3_900)
    }

    func testAnEditedTransactionIsShownOnTheNextReload() throws {
        let repository = try makeRepository()
        let model = InsightsViewModel(repository: repository, settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: SignpostRecorder().makeReporter(), computesOffMain: false)
        model.reload()
        try repository.setUserCategory(.coffee, forTransactionIDs: ["mar1"])
        model.reload()
        XCTAssertEqual(model.byCategory.map(\.category), [.eatingOut, .coffee])
    }

    func testChangedBudgetsAreShownOnTheNextReload() throws {
        let settings = makeSettings()
        let model = InsightsViewModel(repository: try makeRepository(), settings: settings, calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: SignpostRecorder().makeReporter(), computesOffMain: false)
        model.reload()
        XCTAssertTrue(model.budgets.isEmpty)
        settings.categoryBudgets = [.groceries: 5_000]
        model.reload()
        XCTAssertEqual(model.budgets.map(\.category), [.groceries])
    }

    func testALoadOvertakenByAnotherMonthIsDropped() async throws {
        let model = InsightsViewModel(repository: try makeRepository(), settings: makeSettings(), calendar: calendar,
                                      now: { self.date(3, 4, 18) }, metrics: SignpostRecorder().makeReporter())
        model.reload()
        model.showPreviousMonth()
        await model.waitForReload()
        // Let March's load finish too, if it's still running.
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(model.totalMinor, 8_000, "February, the month asked for last")
        XCTAssertFalse(model.isLoading)
    }
}
