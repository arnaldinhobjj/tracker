import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

/// A goal reaching its target: the page is told to celebrate, and "Mark as done" moves it to the
/// Completed section (kept in the preferences, so "Delete all my data" clears it).
@MainActor
final class GoalDoneTests: XCTestCase {
    // Keep the container alive for the whole test.
    private lazy var container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
    private lazy var repository = GoalRepository(container: container)
    private let suiteName = "GoalDoneTests.\(UUID().uuidString)"
    private lazy var defaults = UserDefaults(suiteName: suiteName)!
    private var now = Date(timeIntervalSince1970: 1_797_336_000) // 15 Dec 2026

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    private func makeModel() -> GoalsModel {
        GoalsModel(repository: repository, defaults: defaults, now: { [unowned self] in now }, feedback: { _ in })
    }

    func testReachingTheTargetAsksThePageToCelebrate() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 40_000))
        let model = makeModel()

        XCTAssertTrue(model.addMoney(5_000, to: "g1"))
        XCTAssertNil(model.justReachedGoalID, "Not there yet")

        XCTAssertTrue(model.addMoney(5_000, to: "g1"))
        XCTAssertEqual(model.justReachedGoalID, "g1")

        model.justReachedGoalID = nil
        XCTAssertTrue(model.addMoney(1_000, to: "g1"))
        XCTAssertNil(model.justReachedGoalID, "Already reached: no second celebration")
    }

    func testAnEditThatReachesTheTargetCelebratesToo() throws {
        let goal = SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 40_000)
        try repository.save(goal)
        let model = makeModel()
        var draft = GoalDraft(goal: goal, suggestedDate: now)
        draft.targetText = "400"

        XCTAssertTrue(model.save(draft, editing: goal))
        XCTAssertEqual(model.justReachedGoalID, "g1")
    }

    func testMarkingDoneMovesTheGoalToCompleted() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 50_000))
        try repository.save(SavingsGoal(id: "g2", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()

        XCTAssertFalse(model.markDone(id: "g2"), "Not reached")
        XCTAssertFalse(model.markDone(id: "gone"))
        XCTAssertTrue(model.markDone(id: "g1"))

        XCTAssertEqual(model.overview.goals.map(\.id), ["g2"])
        XCTAssertEqual(model.overview.completed.map(\.id), ["g1"])
        XCTAssertEqual(model.completedDate(id: "g1"), now)
        XCTAssertEqual(model.goal(id: "g1")?.name, "Bike", "A done goal's page still finds it")
        XCTAssertEqual(CompletedGoals(defaults: defaults).date(for: "g1"), now, "Kept in the preferences")
        XCTAssertEqual(makeModel().overview.completed.map(\.id), ["g1"], "Still done after a relaunch")
    }

    func testMovingBackPutsItWithTheGoalsAgain() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 50_000))
        let model = makeModel()
        model.markDone(id: "g1")

        model.moveBack(id: "g1")

        XCTAssertEqual(model.overview.goals.map(\.id), ["g1"])
        XCTAssertTrue(model.overview.completed.isEmpty)
        XCTAssertNil(defaults.object(forKey: CompletedGoals.defaultsKey))
    }

    func testRaisingTheTargetOfADoneGoalBringsItBack() throws {
        let goal = SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 50_000)
        try repository.save(goal)
        let model = makeModel()
        model.markDone(id: "g1")
        var draft = GoalDraft(goal: goal, suggestedDate: now)
        draft.targetText = "800"

        XCTAssertTrue(model.save(draft, editing: goal))

        XCTAssertEqual(model.overview.goals.map(\.id), ["g1"])
        XCTAssertTrue(model.overview.completed.isEmpty)
        XCTAssertNil(CompletedGoals(defaults: defaults).date(for: "g1"), "The mark is dropped, not just hidden")
    }

    func testASyncThatTakesADoneGoalBelowItsTargetDropsTheMarkForGood() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 50_000))
        let model = makeModel()
        model.markDone(id: "g1")

        // Another device raised the target.
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 80_000, savedMinor: 50_000))
        model.reload()
        XCTAssertEqual(model.overview.goals.map(\.id), ["g1"])
        XCTAssertNil(CompletedGoals(defaults: defaults).date(for: "g1"))

        // Reaching the new target celebrates again instead of jumping back to Completed.
        XCTAssertTrue(model.addMoney(30_000, to: "g1"))
        XCTAssertEqual(model.overview.goals.map(\.id), ["g1"])
        XCTAssertEqual(model.justReachedGoalID, "g1")
    }

    func testDeletingADoneGoalDropsItsMark() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Bike", targetMinor: 50_000, savedMinor: 50_000))
        let model = makeModel()
        model.markDone(id: "g1")

        XCTAssertTrue(model.delete(id: "g1"))

        XCTAssertTrue(model.overview.hasNoGoals)
        XCTAssertNil(defaults.object(forKey: CompletedGoals.defaultsKey))
    }
}
