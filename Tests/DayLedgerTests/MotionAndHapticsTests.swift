import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

/// Animated numbers and rings, light haptics on key actions, and sample-data goals.
@MainActor
final class MotionAndHapticsTests: XCTestCase {
    private var played: [FeedbackEvent] = []
    private var savedPlayer: (@MainActor (FeedbackEvent) -> Void)?
    private var savedOnChange: (@MainActor () -> Void)?

    override func setUp() async throws {
        played = []
        savedPlayer = Haptics.player
        savedOnChange = SampleDataMode.onChange
        Haptics.throttle = FeedbackThrottle()
        Haptics.player = { [weak self] event in self?.played.append(event) }
    }

    override func tearDown() async throws {
        if let savedPlayer { Haptics.player = savedPlayer }
        Haptics.throttle = FeedbackThrottle()
        SampleDataMode.onChange = savedOnChange
        SampleDataMode.eraseSettings()
    }

    // MARK: Motion

    func testReduceMotionTurnsAnimationsOff() {
        XCTAssertNil(Design.Motion.animation(Design.Motion.ring, reduceMotion: true))
        XCTAssertNotNil(Design.Motion.animation(Design.Motion.ring, reduceMotion: false))
    }

    func testARingThatFillsOnAppearStartsEmptyUnlessMotionIsReduced() {
        XCTAssertEqual(ProgressRingMath.drawnFraction(0.6, fillsOnAppear: true, hasAppeared: false, reduceMotion: false), 0)
        XCTAssertEqual(ProgressRingMath.drawnFraction(0.6, fillsOnAppear: true, hasAppeared: true, reduceMotion: false), 0.6)
        XCTAssertEqual(ProgressRingMath.drawnFraction(0.6, fillsOnAppear: true, hasAppeared: false, reduceMotion: true), 0.6,
                       "With Reduce Motion the value is shown straight away")
        XCTAssertEqual(ProgressRingMath.drawnFraction(0.6, fillsOnAppear: false, hasAppeared: false, reduceMotion: false), 0.6)
        XCTAssertEqual(ProgressRingMath.drawnFraction(1.7, fillsOnAppear: false, hasAppeared: true, reduceMotion: false), 1)
    }

    // MARK: Haptics

    func testABurstOfTheSameTapPlaysOnce() {
        let now = Date()
        Haptics.play(.categoryChanged, now: now)
        Haptics.play(.categoryChanged, now: now)
        Haptics.play(.budgetSaved, now: now)
        XCTAssertEqual(played, [.categoryChanged, .budgetSaved])
    }

    func testAddingMoneyTapsAndReachingTheGoalTapsDifferently() throws {
        let container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
        let repository = GoalRepository(container: container)
        try repository.save(SavingsGoal(id: "g1", name: "Holiday", targetMinor: 10_000, savedMinor: 2_000))
        Haptics.player = { _ in XCTFail("The model's own feedback is used") }
        let model = GoalsModel(repository: repository, feedback: { [weak self] in self?.played.append($0) })

        XCTAssertTrue(model.addMoney(5_000, to: "g1"))
        XCTAssertEqual(played, [.moneyAdded])
        XCTAssertTrue(model.addMoney(3_000, to: "g1"))
        XCTAssertEqual(played, [.moneyAdded, .goalReached])

        XCTAssertFalse(model.addMoney(0, to: "g1"))
        XCTAssertFalse(model.addMoney(1_000, to: "gone"))
        XCTAssertEqual(played, [.moneyAdded, .goalReached], "Nothing added, no tap")
        withExtendedLifetime(container) {}
    }

    func testSavingBudgetsTapsButFillingInSampleBudgetsDoesNot() async throws {
        let environment = SampleDataMode.makeEnvironment(configuration: AppConfiguration.fromBundle())
        XCTAssertEqual(environment.settings.categoryBudgets, SampleData.budgets)
        // Let the watcher start (it does on the next turn) and see that the seeding was silent.
        try await waitUntil { false }
        XCTAssertEqual(played, [])

        environment.settings.categoryBudgets = [.coffee: 5_000]
        try await waitUntil { [weak self] in self?.played == [.budgetSaved] }
        XCTAssertEqual(played, [.budgetSaved])

        Haptics.throttle = FeedbackThrottle()
        environment.settings.categoryBudgets = [:]
        try await waitUntil { false }
        XCTAssertEqual(played, [.budgetSaved], "Clearing them all (as Erase all data does) is silent")
    }

    // MARK: Sample data goals

    func testSampleDataComesWithSampleGoalsThatNeverSync() {
        let environment = SampleDataMode.makeEnvironment(configuration: AppConfiguration.fromBundle())
        let goals = environment.cloudSync.goals.goals()

        XCTAssertEqual(goals.count, 3)
        XCTAssertTrue(goals.allSatisfy(SampleData.isSample))
        XCTAssertFalse(environment.cloudSync.syncsAccount, "No account and no backend: nothing can upload them")
        XCTAssertNil(environment.cloudREST)

        let model = GoalsModel(environment: environment)
        XCTAssertEqual(model.overview.goals.count, 3)
        XCTAssertGreaterThan(model.overview.savedMinor, 0)
    }

    /// Gives queued main-actor work up to half a second, returning early once `done` is true.
    private func waitUntil(_ done: @MainActor () -> Bool?) async throws {
        for _ in 0..<10 {
            if done() == true { return }
            try await Task.sleep(for: .milliseconds(50))
        }
    }
}
