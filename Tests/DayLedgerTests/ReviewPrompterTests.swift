import SharedModels
import XCTest
@testable import DayLedger

@MainActor
final class ReviewPrompterTests: XCTestCase {
    private let day: TimeInterval = 24 * 60 * 60
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(opens: Int, firstOpenDaysAgo: Double = 100, askedDaysAgo: [Double] = [],
                       askedForOpens: Bool = false, lastMonth: String? = nil) -> ReviewPromptState {
        ReviewPromptState(firstOpen: start.addingTimeInterval(-firstOpenDaysAgo * day), lastOpen: start, openCount: opens,
                          askedAt: askedDaysAgo.map { start.addingTimeInterval(-$0 * day) },
                          askedForOpens: askedForOpens, lastMonthAskedFor: lastMonth)
    }

    private func context(bank: Bool = true, error: Bool = false, month: FinishedMonth? = nil) -> ReviewPromptContext {
        ReviewPromptContext(hasConnectedBank: bank, isShowingError: error, finishedMonth: month)
    }

    /// A month that ended `endedDaysAgo` days before `start`.
    private func month(_ key: String = "2026-11", limit: Int = 50_000, spent: Int = 30_000, endedDaysAgo: Double = 3) -> FinishedMonth {
        FinishedMonth(key: key, end: start.addingTimeInterval(-endedDaysAgo * day), limitMinor: limit, spentMinor: spent)
    }

    private func moment(_ state: ReviewPromptState, _ context: ReviewPromptContext) -> ReviewMoment? {
        ReviewPromptPolicy.moment(state: state, context: context, now: start)
    }

    // MARK: Counting opens

    func testOpensAreCountedOncePerVisit() {
        var state = ReviewPromptPolicy.registeringOpen(ReviewPromptState(), at: start)
        XCTAssertEqual(state.openCount, 1)
        XCTAssertEqual(state.firstOpen, start)

        // Back within half an hour: the same open.
        state = ReviewPromptPolicy.registeringOpen(state, at: start.addingTimeInterval(10 * 60))
        XCTAssertEqual(state.openCount, 1)

        state = ReviewPromptPolicy.registeringOpen(state, at: start.addingTimeInterval(31 * 60))
        XCTAssertEqual(state.openCount, 2)
        XCTAssertEqual(state.firstOpen, start)

        // The clock went backwards: still an open, never stuck.
        state = ReviewPromptPolicy.registeringOpen(state, at: start.addingTimeInterval(-day))
        XCTAssertEqual(state.openCount, 3)
    }

    // MARK: When not to ask

    func testNeverAsksOnFirstLaunch() {
        let first = ReviewPromptPolicy.registeringOpen(ReviewPromptState(), at: start)
        XCTAssertNil(moment(first, context(month: month())))
        // Even with everything else in place.
        XCTAssertNil(moment(state(opens: 1), context(month: month())))
        XCTAssertNil(moment(ReviewPromptState(), context(month: month())))
    }

    func testNeverAsksDuringAnError() {
        XCTAssertNil(moment(state(opens: 10), context(error: true)))
        XCTAssertNil(moment(state(opens: 10), context(error: true, month: month())))
    }

    func testNothingGoodHappenedMeansNoAsk() {
        XCTAssertNil(moment(state(opens: 5), context()))
        XCTAssertNil(moment(state(opens: 50), context(bank: false)))
    }

    // MARK: Tenth open

    func testAsksOnTenthOpenWithConnectedBank() {
        XCTAssertNil(moment(state(opens: 9), context()))
        XCTAssertEqual(moment(state(opens: 10), context()), .tenthOpen)
        XCTAssertNil(moment(state(opens: 10), context(bank: false)))
        // The bank was connected after the tenth open.
        XCTAssertEqual(moment(state(opens: 14), context()), .tenthOpen)
    }

    func testTenthOpenAsksOnlyOnce() {
        let asked = ReviewPromptPolicy.recording(.tenthOpen, in: state(opens: 10), at: start)
        XCTAssertTrue(asked.askedForOpens)
        XCTAssertEqual(asked.askedAt, [start])
        XCTAssertNil(ReviewPromptPolicy.moment(state: asked, context: context(), now: start.addingTimeInterval(200 * day)))
    }

    // MARK: Month under budget

    func testAsksAfterMonthFinishedUnderBudget() {
        XCTAssertEqual(moment(state(opens: 2), context(bank: false, month: month())), .monthUnderBudget("2026-11"))
        // Exactly on budget counts.
        XCTAssertEqual(moment(state(opens: 2), context(month: month(spent: 50_000))), .monthUnderBudget("2026-11"))
        // The month wins over the tenth open.
        XCTAssertEqual(moment(state(opens: 10), context(month: month())), .monthUnderBudget("2026-11"))
    }

    func testOverBudgetOrEmptyMonthDoesNotAsk() {
        XCTAssertNil(moment(state(opens: 2), context(month: month(spent: 50_001))))
        // No spending recorded: nothing was achieved.
        XCTAssertNil(moment(state(opens: 2), context(month: month(spent: 0))))
        XCTAssertNil(moment(state(opens: 2), context(month: month(limit: 0, spent: 0))))
    }

    func testMonthNeedsTheAppToHaveBeenInUse() {
        // Installed five days before the month ended.
        XCTAssertNil(moment(state(opens: 4, firstOpenDaysAgo: 8), context(month: month())))
        XCTAssertNotNil(moment(state(opens: 4, firstOpenDaysAgo: 17), context(month: month())))
    }

    func testSameMonthAsksOnlyOnce() {
        let asked = ReviewPromptPolicy.recording(.monthUnderBudget("2026-11"), in: state(opens: 3), at: start)
        XCTAssertEqual(asked.lastMonthAskedFor, "2026-11")
        let later = start.addingTimeInterval(40 * day)
        XCTAssertNil(ReviewPromptPolicy.moment(state: asked, context: context(bank: false, month: month()), now: later))
        XCTAssertEqual(ReviewPromptPolicy.moment(state: asked, context: context(bank: false, month: month("2026-12")), now: later),
                       .monthUnderBudget("2026-12"))
    }

    // MARK: Limits

    func testAtMostThreeTimesIn365Days() {
        XCTAssertNil(moment(state(opens: 20, askedDaysAgo: [300, 200, 100]), context(month: month())))
        XCTAssertNil(moment(state(opens: 20, askedDaysAgo: [364, 200, 100]), context(month: month())))
        // The oldest request is now more than a year old.
        XCTAssertNotNil(moment(state(opens: 20, askedDaysAgo: [366, 200, 100]), context(month: month())))
        XCTAssertNotNil(moment(state(opens: 20, askedDaysAgo: [200, 100]), context(month: month())))
    }

    func testNeverTwiceWithinThirtyDays() {
        XCTAssertNil(moment(state(opens: 20, askedDaysAgo: [29]), context(month: month())))
        XCTAssertNotNil(moment(state(opens: 20, askedDaysAgo: [31]), context(month: month())))
    }

    func testRecordingDropsRequestsOlderThanAYear() {
        let asked = ReviewPromptPolicy.recording(.tenthOpen, in: state(opens: 10, askedDaysAgo: [400, 100]), at: start)
        XCTAssertEqual(asked.askedAt, [start.addingTimeInterval(-100 * day), start])
    }

    func testAYearOfGoodMonthsAsksThreeTimes() {
        var current = state(opens: 2)
        var asks = 0
        for monthIndex in 0..<12 {
            let now = start.addingTimeInterval(Double(monthIndex) * 30.5 * day)
            current = ReviewPromptPolicy.registeringOpen(current, at: now)
            let finished = FinishedMonth(key: "m\(monthIndex)", end: now.addingTimeInterval(-day), limitMinor: 100, spentMinor: 50)
            if let moment = ReviewPromptPolicy.moment(state: current, context: context(month: finished), now: now) {
                current = ReviewPromptPolicy.recording(moment, in: current, at: now)
                asks += 1
            }
        }
        XCTAssertEqual(asks, 3)
    }

    // MARK: Last month against the budgets

    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func tx(_ id: String, _ pence: Int, _ category: SpendCategory, on date: Date) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: id, rawDescription: id, amountMinor: pence,
                        direction: .debit, bankCategory: "PURCHASE", category: category,
                        timestamp: date, hasTime: true, isPending: false)
    }

    func testFinishedMonthIsThePreviousCalendarMonth() {
        let all = [
            tx("nov-food", 12_000, .groceries, on: date(2026, 11, 3)),
            tx("nov-coffee", 900, .coffee, on: date(2026, 11, 20)),
            tx("nov-unbudgeted", 99_000, .travel, on: date(2026, 11, 21)),
            tx("dec-food", 70_000, .groceries, on: date(2026, 12, 2)),
            tx("oct-food", 70_000, .groceries, on: date(2026, 10, 30)),
        ]
        var asked: (Date, Date)?
        let month = ReviewPromptPolicy.finishedMonth(
            budgets: [.groceries: 20_000, .coffee: 2_000, .shopping: 0], now: date(2026, 12, 11), calendar: utc,
            transactions: { start, end in
                asked = (start, end)
                return all.filter { $0.timestamp >= start && $0.timestamp < end }
            }
        )
        XCTAssertEqual(month?.key, "2026-11")
        XCTAssertEqual(month?.limitMinor, 22_000)
        XCTAssertEqual(month?.spentMinor, 12_900)
        XCTAssertEqual(month?.isUnderBudget, true)
        XCTAssertEqual(asked?.0, utc.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        XCTAssertEqual(asked?.1, utc.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        XCTAssertEqual(month?.end, asked?.1)
    }

    func testFinishedMonthAcrossNewYearAndWithoutBudgets() {
        let january = ReviewPromptPolicy.finishedMonth(budgets: [.groceries: 20_000], now: date(2027, 1, 5), calendar: utc,
                                                       transactions: { _, _ in [] })
        XCTAssertEqual(january?.key, "2026-12")
        XCTAssertEqual(january?.isUnderBudget, false) // nothing spent

        XCTAssertNil(ReviewPromptPolicy.finishedMonth(budgets: [:], now: date(2027, 1, 5), calendar: utc, transactions: { _, _ in [] }))
        XCTAssertNil(ReviewPromptPolicy.finishedMonth(budgets: [.groceries: 0], now: date(2027, 1, 5), calendar: utc,
                                                      transactions: { _, _ in [] }))
    }

    // MARK: Storage

    func testPrompterPersistsStateUnderItsOwnKey() {
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        var now = start
        let prompter = ReviewPrompter(defaults: defaults, now: { now })
        XCTAssertEqual(prompter.state, ReviewPromptState())

        prompter.registerOpen()
        XCTAssertNil(prompter.takeMoment(context())) // first launch
        for _ in 1..<10 {
            now = now.addingTimeInterval(day)
            prompter.registerOpen()
        }
        XCTAssertNotNil(defaults.data(forKey: ReviewPrompter.storageKey))

        // A new instance (next launch) continues from the stored state.
        let relaunched = ReviewPrompter(defaults: defaults, now: { now })
        XCTAssertEqual(relaunched.state.openCount, 10)
        XCTAssertNil(relaunched.takeMoment(context(error: true)))
        XCTAssertEqual(relaunched.takeMoment(context()), .tenthOpen)
        // Asking is remembered, so it doesn't ask again.
        XCTAssertNil(relaunched.takeMoment(context()))
        XCTAssertEqual(ReviewPrompter(defaults: defaults, now: { now }).state.askedAt, [now])
    }
}
