@testable import SharedModels
import XCTest

final class GoalWidgetDepositsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var snapshot: GoalWidgetSnapshot {
        GoalWidgetSnapshot(goals: [
            .init(id: "holiday", name: "Holiday", savedMinor: 30_000, targetMinor: 120_000),
            .init(id: "laptop", name: "Laptop", savedMinor: 100_000, targetMinor: 100_000, isDone: true),
        ], generatedAt: now)
    }

    private func makeStore() -> GoalWidgetDepositStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return GoalWidgetDepositStore(next: GoalWidgetStore(fileURL: folder.appendingPathComponent(GoalWidgetStore.fileName)))
    }

    func testWaitingDepositsShowOnTheirGoalButNotOnADoneOrMissingOne() {
        let shown = snapshot.applying([
            GoalWidgetDeposit(goalID: "holiday", amountMinor: 1_000, date: now),
            GoalWidgetDeposit(goalID: "holiday", amountMinor: 1_000, date: now),
            GoalWidgetDeposit(goalID: "laptop", amountMinor: 1_000, date: now),
            GoalWidgetDeposit(goalID: "gone", amountMinor: 1_000, date: now),
        ])
        XCTAssertEqual(shown.goals.map(\.savedMinor), [32_000, 100_000])
        XCTAssertEqual(snapshot.applying([]), snapshot)
    }

    func testTheStoreKeepsDepositsNotedWhileTheAppWasAddingOthers() throws {
        let store = makeStore()
        XCTAssertEqual(store.load(), [])
        let first = GoalWidgetDeposit(goalID: "holiday", amountMinor: 1_000, date: now)
        try store.append(first)
        let taken = store.load()
        let second = GoalWidgetDeposit(goalID: "holiday", amountMinor: 2_000, date: now)
        try store.append(second) // The widget tapped again while the app was adding the first.

        store.remove(ids: Set(taken.map(\.id)))
        XCTAssertEqual(store.load(), [second])
        store.remove(ids: [second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path), "No file left once all are added")
    }

    func testTheButtonsAmountIsWholePoundsWithinItsRange() {
        XCTAssertEqual(GoalWidgetAddAmount.minorUnits(pounds: GoalWidgetAddAmount.defaultPounds), 1_000)
        XCTAssertEqual(GoalWidgetAddAmount.minorUnits(pounds: 0), 100)
        XCTAssertEqual(GoalWidgetAddAmount.minorUnits(pounds: 5_000), 100_000)
    }
}
