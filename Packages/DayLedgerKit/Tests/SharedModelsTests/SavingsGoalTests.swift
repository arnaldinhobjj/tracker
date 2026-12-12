@testable import SharedModels
import XCTest

final class SavingsGoalTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func goal(target: Int, saved: Int, by targetDate: Date? = nil) -> SavingsGoal {
        SavingsGoal(id: "g", name: "Holiday", targetMinor: target, savedMinor: saved, targetDate: targetDate)
    }

    func testProgress() {
        let quarter = goal(target: 120_000, saved: 30_000)
        XCTAssertEqual(quarter.fraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(quarter.remainingMinor, 90_000)
        XCTAssertFalse(quarter.isReached)

        let nothing = goal(target: 120_000, saved: 0)
        XCTAssertEqual(nothing.fraction, 0)
        XCTAssertEqual(nothing.remainingMinor, 120_000)
    }

    func testAReachedGoalStopsAtTheTarget() {
        let exact = goal(target: 50_000, saved: 50_000)
        XCTAssertTrue(exact.isReached)
        XCTAssertEqual(exact.fraction, 1)
        XCTAssertEqual(exact.remainingMinor, 0)

        let over = goal(target: 50_000, saved: 65_000)
        XCTAssertTrue(over.isReached)
        XCTAssertEqual(over.fraction, 1, "Never more than the whole goal")
        XCTAssertEqual(over.remainingMinor, 0, "Never negative")
    }

    func testOddAmountsDontBreakTheMaths() {
        let noTarget = goal(target: 0, saved: 500)
        XCTAssertEqual(noTarget.fraction, 0)
        XCTAssertEqual(noTarget.remainingMinor, 0)
        XCTAssertFalse(noTarget.isReached, "A goal without a target is never reached")

        let negative = goal(target: 10_000, saved: -500)
        XCTAssertEqual(negative.fraction, 0)
        XCTAssertEqual(negative.remainingMinor, 10_000)
    }

    func testMonthsRemainingCountsAStartedMonthAsAWholeOne() {
        let now = date(2026, 12, 11)
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2027, 3, 11)).monthsRemaining(now: now, calendar: calendar), 3)
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2027, 3, 12)).monthsRemaining(now: now, calendar: calendar), 4)
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2027, 3, 10)).monthsRemaining(now: now, calendar: calendar), 3)
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2026, 12, 12)).monthsRemaining(now: now, calendar: calendar), 1)
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2026, 12, 11, 1)).monthsRemaining(now: now, calendar: calendar), 1,
                       "The target date itself still counts, whatever the time of day")
        XCTAssertEqual(goal(target: 1, saved: 0, by: date(2027, 12, 11)).monthsRemaining(now: now, calendar: calendar), 12)
        XCTAssertNil(goal(target: 1, saved: 0, by: date(2026, 12, 10)).monthsRemaining(now: now, calendar: calendar), "Passed")
        XCTAssertNil(goal(target: 1, saved: 0).monthsRemaining(now: now, calendar: calendar), "No deadline")
    }

    func testAmountPerMonthNeeded() {
        let now = date(2026, 12, 11)
        // £900 left over 3 months.
        XCTAssertEqual(goal(target: 120_000, saved: 30_000, by: date(2027, 3, 11)).monthlyAmountNeededMinor(now: now, calendar: calendar),
                       30_000)
        // Over 4 started months.
        XCTAssertEqual(goal(target: 120_000, saved: 30_000, by: date(2027, 3, 20)).monthlyAmountNeededMinor(now: now, calendar: calendar),
                       22_500)
        // Due within the month: all of it.
        XCTAssertEqual(goal(target: 120_000, saved: 30_000, by: date(2026, 12, 25)).monthlyAmountNeededMinor(now: now, calendar: calendar),
                       90_000)
    }

    func testAmountPerMonthIsRoundedUpSoThatItGetsThere() {
        let now = date(2026, 12, 11)
        let needed = goal(target: 10_000, saved: 0, by: date(2027, 3, 11)).monthlyAmountNeededMinor(now: now, calendar: calendar)
        XCTAssertEqual(needed, 3_334, "£100 over 3 months is £33.34, not £33.33")
        XCTAssertGreaterThanOrEqual((needed ?? 0) * 3, 10_000)
    }

    func testNoAmountPerMonthWithoutADeadlineOnceReachedOrWhenOverdue() {
        let now = date(2026, 12, 11)
        XCTAssertNil(goal(target: 120_000, saved: 30_000).monthlyAmountNeededMinor(now: now, calendar: calendar))
        XCTAssertNil(goal(target: 50_000, saved: 50_000, by: date(2027, 3, 11)).monthlyAmountNeededMinor(now: now, calendar: calendar))
        XCTAssertNil(goal(target: 120_000, saved: 30_000, by: date(2026, 11, 30)).monthlyAmountNeededMinor(now: now, calendar: calendar))
    }

    func testOverdue() {
        let now = date(2026, 12, 11)
        XCTAssertTrue(goal(target: 120_000, saved: 30_000, by: date(2026, 12, 10)).isOverdue(now: now, calendar: calendar))
        XCTAssertFalse(goal(target: 120_000, saved: 30_000, by: date(2026, 12, 11, 1)).isOverdue(now: now, calendar: calendar),
                       "The target date itself is still in time")
        XCTAssertFalse(goal(target: 120_000, saved: 120_000, by: date(2026, 12, 10)).isOverdue(now: now, calendar: calendar),
                       "A reached goal is never overdue")
        XCTAssertFalse(goal(target: 120_000, saved: 30_000).isOverdue(now: now, calendar: calendar))
    }

    func testAGoalSurvivesBeingEncodedAndDecoded() throws {
        let original = goal(target: 120_000, saved: 30_000, by: date(2027, 3, 11))
        XCTAssertEqual(try JSONDecoder().decode(SavingsGoal.self, from: JSONEncoder().encode(original)), original)
        let open = SavingsGoal(name: "Rainy day", targetMinor: 50_000)
        XCTAssertEqual(open.savedMinor, 0)
        XCTAssertNil(open.targetDate)
        XCTAssertFalse(open.id.isEmpty)
    }
}
