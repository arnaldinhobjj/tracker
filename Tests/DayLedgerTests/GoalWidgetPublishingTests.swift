import BankKit
import SharedModels
import SwiftData
import XCTest
@testable import DayLedger

/// The widget publisher writes the goals for the savings goal widget next to the spending snapshot,
/// only with a real widget store, and only when something the widget shows changed.
@MainActor
final class GoalWidgetPublishingTests: XCTestCase {
    // Keep the container alive for the whole test.
    private lazy var container = PersistenceController.makeContainer(appGroupID: "", inMemory: true)
    private lazy var goals = GoalRepository(container: container)
    private let now = Date(timeIntervalSince1970: 1_797_076_800) // 12 Dec 2026

    private func makeDefaults() -> UserDefaults {
        let name = "goal-widget-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func makeStore() -> WidgetSnapshotStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("goal-widget-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return WidgetSnapshotStore(fileURL: directory.appendingPathComponent("widget-snapshot.json"))
    }

    private func makePublisher(store: WidgetSnapshotStore?, defaults: UserDefaults, reloads: @escaping () -> Void) -> WidgetPublisher {
        let publisher = WidgetPublisher(store: store,
                                        repository: TransactionRepository(container: container),
                                        bank: MockBankService(connected: true), reload: {}, sendToWatch: { _ in },
                                        reloadGoals: reloads)
        publisher.attachGoals(goals, defaults: defaults)
        return publisher
    }

    func testPublishesGoalsAndReloadsOnlyWhenTheyChange() throws {
        let store = makeStore()
        var reloads = 0
        let publisher = makePublisher(store: store, defaults: makeDefaults()) { reloads += 1 }
        let holiday = SavingsGoal(id: "holiday", name: "Holiday", targetMinor: 120_000, savedMinor: 30_000)
        try goals.save(holiday, now: now)

        XCTAssertTrue(publisher.publishGoals(now: now))
        XCTAssertEqual(reloads, 1)
        let written = try XCTUnwrap(GoalWidgetStore(next: store).load())
        XCTAssertEqual(written.goals.map(\.id), ["holiday"])
        XCTAssertEqual(written.goals.first?.remainingMinor, 90_000)

        XCTAssertFalse(publisher.publishGoals(now: now.addingTimeInterval(60)), "Nothing the widget shows changed")
        publisher.publish(now: now)
        XCTAssertEqual(reloads, 1)

        try goals.save(holiday.adding(10_000), now: now)
        XCTAssertTrue(publisher.publishGoals(now: now))
        XCTAssertEqual(reloads, 2)
        XCTAssertEqual(GoalWidgetStore(next: store).load()?.goals.first?.savedMinor, 40_000)
    }

    func testDoneGoalsAreMarkedSoEditWidgetLeavesThemOut() throws {
        let store = makeStore()
        let defaults = makeDefaults()
        let laptop = SavingsGoal(id: "laptop", name: "Laptop", targetMinor: 100_000, savedMinor: 100_000)
        try goals.save(laptop, now: now)
        try goals.save(SavingsGoal(id: "car", name: "Car", targetMinor: 500_000), now: now)
        var marks = CompletedGoals()
        marks.markDone(laptop, at: now)
        marks.save(to: defaults)

        makePublisher(store: store, defaults: defaults) {}.publishGoals(now: now)
        let written = try XCTUnwrap(GoalWidgetStore(next: store).load())
        XCTAssertEqual(written.choosable.map(\.id), ["car"])
        XCTAssertEqual(written.goal(for: "laptop")?.isDone, true)
    }

    func testWithoutAWidgetStoreNoGoalsAreWritten() throws {
        // Sample data, UI tests and the developer account run without a store.
        var reloads = 0
        try goals.save(SavingsGoal(id: "sample-goal-1", name: "Holiday", targetMinor: 1_000), now: now)
        let publisher = makePublisher(store: nil, defaults: makeDefaults()) { reloads += 1 }
        XCTAssertFalse(publisher.publishGoals(now: now))
        publisher.publish(now: now)
        publisher.clear()
        XCTAssertEqual(reloads, 0)
    }

    func testClearingRemovesTheGoals() throws {
        let store = makeStore()
        var reloads = 0
        try goals.save(SavingsGoal(id: "car", name: "Car", targetMinor: 500_000), now: now)
        let publisher = makePublisher(store: store, defaults: makeDefaults()) { reloads += 1 }
        publisher.publishGoals(now: now)
        publisher.clear()
        XCTAssertNil(GoalWidgetStore(next: store).load())
        XCTAssertEqual(reloads, 2)
    }

    func testMarkingDoneAndMovingBackUpdateTheWidget() throws {
        let store = makeStore()
        let defaults = makeDefaults()
        let publisher = makePublisher(store: store, defaults: defaults) {}
        let laptop = SavingsGoal(id: "laptop", name: "Laptop", targetMinor: 100_000, savedMinor: 100_000)
        try goals.save(laptop, now: now)
        let model = GoalsModel(repository: goals, defaults: defaults, now: { [now] in now },
                               afterMarksChange: { publisher.publishGoals() })

        XCTAssertTrue(model.markDone(id: "laptop"))
        XCTAssertEqual(GoalWidgetStore(next: store).load()?.goal(for: "laptop")?.isDone, true)
        model.moveBack(id: "laptop")
        XCTAssertEqual(GoalWidgetStore(next: store).load()?.goal(for: "laptop")?.isDone, false)
    }

    func testAGoalLinkIsTakenOnlyByTheGoalCenter() {
        let center = GoalLinkCenter()
        XCTAssertFalse(center.handle(url: URL(string: "dayledger://today")!))
        XCTAssertNil(center.pendingGoalID)
        XCTAssertTrue(center.handle(url: GoalWidgetLink.url(goalID: "holiday")))
        XCTAssertEqual(center.pendingGoalID, "holiday")
        center.reset()
        XCTAssertNil(center.pendingGoalID)
    }

    func testAnotherLinkClosesTheGoalPage() {
        let center = GoalLinkCenter()
        center.presentedGoalID = "holiday"
        center.dismiss()
        XCTAssertNil(center.presentedGoalID)
        XCTAssertNil(center.pendingGoalID)
    }
}
