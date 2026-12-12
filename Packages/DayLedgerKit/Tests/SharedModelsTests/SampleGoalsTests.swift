@testable import SharedModels
import XCTest

final class SampleGoalsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 15))!
    }

    func testEveryGoalIsMarkedAsSample() {
        let goals = SampleData.goals(asOf: date(2026, 12, 12), calendar: calendar)
        XCTAssertEqual(goals.count, 3)
        XCTAssertTrue(goals.allSatisfy(SampleData.isSample))
        XCTAssertEqual(Set(goals.map(\.id)).count, goals.count, "Ids are unique")
        XCTAssertFalse(SampleData.isSample(SavingsGoal(name: "Holiday", targetMinor: 100)), "A real goal has a UUID")
    }

    func testTheGoalsShowEachKindOfStatus() {
        let now = date(2026, 12, 12)
        let statuses = SampleData.goals(asOf: now, calendar: calendar).map { $0.status(now: now, calendar: calendar) }
        XCTAssertTrue(statuses.contains { if case .monthly = $0 { true } else { false } }, "\(statuses)")
        XCTAssertTrue(statuses.contains { if case .open = $0 { true } else { false } }, "\(statuses)")
        XCTAssertTrue(statuses.contains(.reached), "\(statuses)")
    }

    func testTheTargetDateMovesWithToday() {
        for now in [date(2024, 1, 31), date(2026, 12, 12), date(2030, 6, 1)] {
            let dated = SampleData.goals(asOf: now, calendar: calendar).compactMap(\.targetDate)
            XCTAssertEqual(dated.count, 1)
            XCTAssertEqual(SampleData.goals(asOf: now, calendar: calendar)[0].monthsRemaining(now: now, calendar: calendar), 7,
                           "Never overdue, whenever sample data is tried")
        }
    }
}
