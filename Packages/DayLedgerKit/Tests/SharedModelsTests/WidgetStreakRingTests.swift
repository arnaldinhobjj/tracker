@testable import SharedModels
import XCTest

final class WidgetStreakRingTests: XCTestCase {
    private func streak(current: Int, best: Int) -> WidgetSnapshot.Streak {
        WidgetSnapshot.Streak(day: Date(timeIntervalSince1970: 0), currentDays: current, bestDays: best,
                              isTodaySafe: true, todayLeftMinor: nil)
    }

    func testProgressIsTheShareOfTheBestRun() {
        XCTAssertEqual(streak(current: 5, best: 12).progressTowardsBest, 5.0 / 12.0, accuracy: 0.0001)
        XCTAssertEqual(streak(current: 3, best: 4).progressTowardsBest, 0.75, accuracy: 0.0001)
    }

    func testProgressIsFullWhenTheRunIsTheRecord() {
        XCTAssertEqual(streak(current: 7, best: 7).progressTowardsBest, 1)
    }

    func testProgressIsEmptyWithoutARunOrARecord() {
        XCTAssertEqual(streak(current: 0, best: 9).progressTowardsBest, 0)
        XCTAssertEqual(streak(current: 0, best: 0).progressTowardsBest, 0)
    }

    func testProgressStaysBetweenEmptyAndFullForOddSnapshots() {
        // An older snapshot could carry a run longer than its record, or a negative count.
        XCTAssertEqual(streak(current: 9, best: 4).progressTowardsBest, 1)
        XCTAssertEqual(streak(current: -2, best: 4).progressTowardsBest, 0)
        XCTAssertEqual(streak(current: 3, best: -1).progressTowardsBest, 0)
    }

    func testPlaceholderShowsAPartFilledRing() throws {
        let streak = try XCTUnwrap(WidgetSnapshot.streakPlaceholder.streak)
        XCTAssertEqual(streak.progressTowardsBest, 5.0 / 12.0, accuracy: 0.0001)
    }

    func testTodayURLLeadsToToday() {
        XCTAssertEqual(TransactionLink.todayURL.absoluteString, "dayledger://today")
        XCTAssertEqual(TransactionLink.target(for: TransactionLink.todayURL), .today)
    }
}
