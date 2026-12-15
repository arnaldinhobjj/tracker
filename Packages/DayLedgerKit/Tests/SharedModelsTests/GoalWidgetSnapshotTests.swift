@testable import SharedModels
import XCTest

final class GoalWidgetSnapshotTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private let holiday = SavingsGoal(id: "holiday", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)
    private let laptop = SavingsGoal(id: "laptop", name: "Laptop", targetMinor: 100_000, savedMinor: 100_000)
    private let car = SavingsGoal(id: "car", name: "Car", targetMinor: 500_000, savedMinor: 10_000)

    private var doneLaptop: CompletedGoals {
        var marks = CompletedGoals()
        marks.markDone(laptop, at: now)
        return marks
    }

    func testListsGoalsBeingSavedForFirstThenDoneOnes() {
        let snapshot = GoalWidgetSnapshot([laptop, holiday, car], completed: doneLaptop, generatedAt: now)
        XCTAssertEqual(snapshot.goals.map(\.id).last, "laptop")
        XCTAssertEqual(Set(snapshot.goals.prefix(2).map(\.id)), ["holiday", "car"])
        XCTAssertEqual(snapshot.goals.map(\.isDone), [false, false, true])
    }

    func testEditWidgetOffersOnlyGoalsNotDone() {
        let snapshot = GoalWidgetSnapshot([laptop, holiday, car], completed: doneLaptop, generatedAt: now)
        XCTAssertFalse(snapshot.choosable.contains { $0.id == "laptop" })
        XCTAssertEqual(snapshot.choosable.count, 2)
    }

    func testAReachedGoalNotMarkedDoneCanStillBeChosen() {
        let snapshot = GoalWidgetSnapshot([laptop], completed: CompletedGoals(), generatedAt: now)
        XCTAssertEqual(snapshot.choosable.map(\.id), ["laptop"])
        XCTAssertTrue(snapshot.goals[0].isReached)
        XCTAssertFalse(snapshot.goals[0].isDone)
    }

    func testFiguresForTheRing() {
        let goal = GoalWidgetSnapshot.Goal(holiday, isDone: false)
        XCTAssertEqual(goal.fraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(goal.percent, 25)
        XCTAssertEqual(goal.remainingMinor, 90_000)
        XCTAssertFalse(goal.isReached)
    }

    func testPercentReaches100OnlyWhenReached() {
        let almost = GoalWidgetSnapshot.Goal(id: "a", name: "A", savedMinor: 99_999, targetMinor: 100_000)
        XCTAssertEqual(almost.percent, 99)
        let over = GoalWidgetSnapshot.Goal(id: "b", name: "B", savedMinor: 150_000, targetMinor: 100_000)
        XCTAssertEqual(over.percent, 100)
        XCTAssertEqual(over.remainingMinor, 0)
    }

    func testADoneGoalShowsAFullRing() {
        let goal = GoalWidgetSnapshot.Goal(laptop, isDone: true)
        XCTAssertEqual(goal.fraction, 1)
        XCTAssertTrue(goal.isReached)
    }

    func testNegativeSavedAmountCountsAsNothing() {
        let goal = GoalWidgetSnapshot.Goal(SavingsGoal(id: "x", name: "X", targetMinor: 1_000, savedMinor: -500), isDone: false)
        XCTAssertEqual(goal.savedMinor, 0)
        XCTAssertEqual(goal.remainingMinor, 1_000)
    }

    func testAWidgetWithoutAChoiceShowsTheFirstGoalBeingSavedFor() {
        let snapshot = GoalWidgetSnapshot(goals: [GoalWidgetSnapshot.Goal(laptop, isDone: true), GoalWidgetSnapshot.Goal(car, isDone: false)],
                                          generatedAt: now)
        XCTAssertEqual(snapshot.goal(for: nil)?.id, "car")
    }

    func testAChosenGoalIsFoundEvenOnceDone() {
        let snapshot = GoalWidgetSnapshot([laptop, holiday], completed: doneLaptop, generatedAt: now)
        XCTAssertEqual(snapshot.goal(for: "laptop")?.isDone, true)
        XCTAssertNil(snapshot.goal(for: "deleted"), "A deleted goal shows nothing, not another goal")
    }

    func testNoGoals() {
        let snapshot = GoalWidgetSnapshot([], completed: CompletedGoals(), generatedAt: now)
        XCTAssertNil(snapshot.goal(for: nil))
        XCTAssertTrue(snapshot.choosable.isEmpty)
    }

    func testSameContentIgnoresWhenItWasMade() {
        let a = GoalWidgetSnapshot([holiday], completed: CompletedGoals(), generatedAt: now)
        let b = GoalWidgetSnapshot([holiday], completed: CompletedGoals(), generatedAt: now.addingTimeInterval(60))
        XCTAssertTrue(a.hasSameContent(as: b))
        let c = GoalWidgetSnapshot([holiday.adding(1_000)], completed: CompletedGoals(), generatedAt: now)
        XCTAssertFalse(a.hasSameContent(as: c))
    }

    func testStoreRoundTripAndSkipsUnchangedWrites() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = GoalWidgetStore(next: WidgetSnapshotStore(fileURL: directory.appendingPathComponent("widget-snapshot.json")))
        XCTAssertEqual(store.fileURL.lastPathComponent, GoalWidgetStore.fileName)
        XCTAssertNil(store.load())

        let snapshot = GoalWidgetSnapshot([holiday, laptop], completed: doneLaptop, generatedAt: now)
        XCTAssertTrue(store.saveIfChanged(snapshot))
        XCTAssertEqual(store.load(), snapshot)
        XCTAssertFalse(store.saveIfChanged(GoalWidgetSnapshot([holiday, laptop], completed: doneLaptop, generatedAt: now.addingTimeInterval(5))))
        store.delete()
        XCTAssertNil(store.load())
    }
}

final class GoalWidgetLinkTests: XCTestCase {
    func testRoundTrip() {
        let url = GoalWidgetLink.url(goalID: "A1-b2 c&3")
        XCTAssertEqual(url.scheme, "dayledger")
        XCTAssertEqual(GoalWidgetLink.goalID(from: url), "A1-b2 c&3")
    }

    func testOtherLinksAreNotGoals() {
        XCTAssertNil(GoalWidgetLink.goalID(from: URL(string: "dayledger://today")!))
        XCTAssertNil(GoalWidgetLink.goalID(from: URL(string: "dayledger://goal")!))
        XCTAssertNil(GoalWidgetLink.goalID(from: URL(string: "dayledger://goal?id=")!))
        XCTAssertNil(GoalWidgetLink.goalID(from: URL(string: "https://goal?id=x")!))
        XCTAssertNil(TransactionLink.target(for: GoalWidgetLink.url(goalID: "x")), "The router leaves goal links alone")
    }
}
