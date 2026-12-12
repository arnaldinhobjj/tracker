import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

@MainActor
final class GoalsModelTests: XCTestCase {
    // Keep the container alive for the whole test.
    private lazy var container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
    private lazy var repository: GoalRepository = {
        let repository = GoalRepository(container: container)
        repository.onDeleted = { [weak self] ids in self?.deleted += ids }
        return repository
    }()
    private var changes = 0
    private var deleted: [String] = []
    private let now = Date(timeIntervalSince1970: 1_797_076_800) // 12 Dec 2026

    private func makeModel() -> GoalsModel {
        GoalsModel(repository: repository, now: { [now] in now }, afterChange: { [weak self] in self?.changes += 1 })
    }

    private func draft(name: String, target: String, saved: String = "") -> GoalDraft {
        var draft = GoalDraft(suggestedDate: now)
        draft.name = name
        draft.targetText = target
        draft.savedText = saved
        return draft
    }

    func testStartsWithTheStoredGoals() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))

        let model = makeModel()

        XCTAssertEqual(model.overview.goals.map(\.id), ["g1"])
        XCTAssertEqual(model.overview.savedMinor, 30_000)
        XCTAssertEqual(model.goal(id: "g1")?.name, "Holiday")
        XCTAssertNil(model.goal(id: "nope"))
    }

    func testCreatingAGoalStoresItAndAsksForASync() {
        let model = makeModel()
        XCTAssertTrue(model.overview.isEmpty)

        XCTAssertTrue(model.save(draft(name: " Holiday ", target: "1200", saved: "300")))

        let stored = repository.goals()
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.name, "Holiday")
        XCTAssertEqual(stored.first?.targetMinor, 120_000)
        XCTAssertEqual(stored.first?.savedMinor, 30_000)
        XCTAssertEqual(model.overview.goals, stored)
        XCTAssertEqual(repository.cloudDirty().count, 1, "A new goal is uploaded at the next sync")
        XCTAssertEqual(changes, 1)
        XCTAssertNil(model.error)
    }

    func testAFormWithProblemsIsNotSaved() {
        let model = makeModel()

        XCTAssertFalse(model.save(draft(name: "", target: "1200")))
        XCTAssertFalse(model.save(draft(name: "Holiday", target: "lots")))

        XCTAssertTrue(repository.goals().isEmpty)
        XCTAssertEqual(changes, 0)
    }

    func testEditingAGoalKeepsItsID() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()
        let original = try XCTUnwrap(model.goal(id: "g1"))
        var edited = GoalDraft(goal: original, suggestedDate: now)
        edited.name = "Summer holiday"
        edited.targetText = "1500"

        XCTAssertTrue(model.save(edited, editing: original))

        XCTAssertEqual(repository.goals(), [SavingsGoal(id: "g1", name: "Summer holiday", targetMinor: 150_000, savedMinor: 30_000)])
        XCTAssertEqual(model.overview.goals.map(\.name), ["Summer holiday"])
        XCTAssertEqual(changes, 1)
    }

    func testEditingKeepsATopUpThatArrivedWhileTheFormWasOpen() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()
        let original = try XCTUnwrap(model.goal(id: "g1"))
        var edited = GoalDraft(goal: original, suggestedDate: now)
        // Another device added £100 and a sync stored it while the form was open.
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 40_000))
        edited.name = "Summer holiday"

        XCTAssertTrue(model.save(edited, editing: original))

        XCTAssertEqual(repository.goals(), [SavingsGoal(id: "g1", name: "Summer holiday", targetMinor: 120_000, savedMinor: 40_000)])
    }

    func testEditingAGoalDeletedMeanwhileBringsItBack() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()
        let original = try XCTUnwrap(model.goal(id: "g1"))
        var edited = GoalDraft(goal: original, suggestedDate: now)
        try repository.delete(id: "g1")
        edited.name = "Summer holiday"

        XCTAssertTrue(model.save(edited, editing: original))

        XCTAssertEqual(repository.goals(), [SavingsGoal(id: "g1", name: "Summer holiday", targetMinor: 120_000, savedMinor: 30_000)])
    }

    func testAddingMoney() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()

        XCTAssertTrue(model.addMoney(5_000, to: "g1"))

        XCTAssertEqual(repository.goal(id: "g1")?.savedMinor, 35_000)
        XCTAssertEqual(model.goal(id: "g1")?.savedMinor, 35_000)
        XCTAssertEqual(changes, 1)
    }

    func testAddingMoneyBuildsOnWhatASyncBroughtIn() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()
        // Another device added £100 and a sync stored it; this screen hasn't reloaded yet.
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 40_000))

        XCTAssertTrue(model.addMoney(5_000, to: "g1"))

        XCTAssertEqual(repository.goal(id: "g1")?.savedMinor, 45_000)
    }

    func testAddingNothingOrToAMissingGoalChangesNothing() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000))
        let model = makeModel()

        XCTAssertFalse(model.addMoney(0, to: "g1"))
        XCTAssertFalse(model.addMoney(-100, to: "g1"))
        XCTAssertFalse(model.addMoney(5_000, to: "gone"))

        XCTAssertEqual(repository.goal(id: "g1")?.savedMinor, 30_000)
        XCTAssertEqual(changes, 0)
    }

    func testDeletingAGoalRemovesItAndTellsCloudSync() throws {
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 120_000))
        try repository.save(SavingsGoal(id: "g2", name: "Bike", targetMinor: 50_000))
        let model = makeModel()

        XCTAssertTrue(model.delete(id: "g1"))

        XCTAssertEqual(repository.goals().map(\.id), ["g2"])
        XCTAssertEqual(model.overview.goals.map(\.id), ["g2"])
        XCTAssertEqual(deleted, ["g1"], "The deletion is queued for the account")
        XCTAssertEqual(changes, 1)
    }

    func testReloadPicksUpGoalsThatArrivedFromASync() throws {
        let model = makeModel()
        try repository.save(SavingsGoal(id: "g9", name: "From my iPad", targetMinor: 10_000))
        XCTAssertTrue(model.overview.isEmpty)

        model.reload()

        XCTAssertEqual(model.overview.goals.map(\.id), ["g9"])
    }
}
