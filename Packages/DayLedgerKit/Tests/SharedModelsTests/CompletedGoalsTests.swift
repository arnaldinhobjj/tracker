import Foundation
@testable import SharedModels
import XCTest

final class CompletedGoalsTests: XCTestCase {
    private let reached = SavingsGoal(id: "bike", name: "Bike", targetMinor: 50_000, savedMinor: 50_000)
    private let saving = SavingsGoal(id: "holiday", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)
    private let day = Date(timeIntervalSince1970: 1_797_336_000) // 15 Dec 2026

    private func freshDefaults() -> UserDefaults {
        let name = "CompletedGoalsTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        // Capture only the name: UserDefaults isn't Sendable, and the block may run elsewhere.
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: name) }
        return defaults
    }

    func testOnlyAReachedGoalCanBeMarkedDone() {
        var marks = CompletedGoals()
        XCTAssertFalse(marks.markDone(saving, at: day))
        XCTAssertNil(marks.date(for: saving.id))
        XCTAssertTrue(marks.markDone(reached, at: day))
        XCTAssertEqual(marks.date(for: reached.id), day)
        XCTAssertTrue(marks.isDone(reached))
    }

    func testMarksSurviveARoundTripThroughDefaults() {
        let defaults = freshDefaults()
        XCTAssertEqual(CompletedGoals(defaults: defaults), CompletedGoals(), "Nothing stored, nothing done")

        var marks = CompletedGoals()
        marks.markDone(reached, at: day)
        marks.save(to: defaults)
        XCTAssertEqual(CompletedGoals(defaults: defaults).date(for: reached.id), day)

        marks.remove(id: reached.id)
        marks.save(to: defaults)
        XCTAssertNil(defaults.object(forKey: CompletedGoals.defaultsKey), "No marks: the key is removed")
    }

    func testUnreadableStoredValueMeansNothingDone() {
        let defaults = freshDefaults()
        defaults.set("garbage", forKey: CompletedGoals.defaultsKey)
        XCTAssertEqual(CompletedGoals(defaults: defaults), CompletedGoals())
    }

    func testAMarkCountsOnlyWhileTheGoalIsReached() {
        let marks = CompletedGoals([reached.id: day])
        var raised = reached
        raised.targetMinor = 80_000
        XCTAssertFalse(marks.isDone(raised), "Target raised after it was done: being saved for again")
    }

    func testKeepOnlyReachedDropsGoneAndUnreachedGoals() {
        var marks = CompletedGoals(["bike": day, "holiday": day, "gone": day])
        marks.keepOnlyReached(in: [reached, saving])
        XCTAssertEqual(marks.dates, ["bike": day])
    }

    func testOverviewListsDoneGoalsApartAndLeavesThemOutOfTheTotals() {
        let concert = SavingsGoal(id: "concert", name: "Concert", targetMinor: 18_000, savedMinor: 18_000)
        let earlier = day.addingTimeInterval(-86_400)
        let marks = CompletedGoals(["bike": earlier, "concert": day])

        let overview = GoalsOverview([reached, saving, concert], completed: marks, now: day)

        XCTAssertEqual(overview.goals.map(\.id), ["holiday"])
        XCTAssertEqual(overview.completed.map(\.id), ["concert", "bike"], "Most recently done first")
        XCTAssertEqual(overview.completed.first?.completedAt, day)
        XCTAssertEqual(overview.savedMinor, 30_000)
        XCTAssertEqual(overview.targetMinor, 120_000)
        XCTAssertEqual(overview.reachedCount, 0)
        XCTAssertFalse(overview.isEmpty)
        XCTAssertFalse(overview.hasNoGoals)
    }

    func testEveryGoalDoneLeavesTheListEmptyButNotGoalless() {
        let overview = GoalsOverview([reached], completed: CompletedGoals([reached.id: day]), now: day)
        XCTAssertTrue(overview.isEmpty, "The Goals card shows nothing being saved for")
        XCTAssertFalse(overview.hasNoGoals)
        XCTAssertTrue(overview.preview().shown.isEmpty)
    }

    func testWithoutMarksTheOverviewIsAsBefore() {
        let overview = GoalsOverview([reached, saving], now: day)
        XCTAssertEqual(overview.goals.map(\.id), ["holiday", "bike"])
        XCTAssertTrue(overview.completed.isEmpty)
        XCTAssertEqual(overview.reachedCount, 1)
    }
}
