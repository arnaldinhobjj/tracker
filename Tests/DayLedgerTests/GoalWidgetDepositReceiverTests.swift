import SharedModels
import XCTest
@testable import DayLedger

/// The goal widget's add button: the app adds what it noted, oldest first, once each.
@MainActor
final class GoalWidgetDepositReceiverTests: XCTestCase {
    func testWaitingDepositsAreAddedOnceInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = GoalWidgetDepositStore(next: GoalWidgetStore(fileURL: folder.appendingPathComponent(GoalWidgetStore.fileName)))
        let early = Date(timeIntervalSince1970: 1_800_000_000)
        try store.append(GoalWidgetDeposit(goalID: "car", amountMinor: 2_000, date: early.addingTimeInterval(60)))
        try store.append(GoalWidgetDeposit(goalID: "holiday", amountMinor: 1_000, date: early))

        var added: [GoalWidgetDeposit] = []
        let receiver = GoalWidgetDepositReceiver(store: store) { added.append($0) }

        XCTAssertEqual(receiver.receive(), 2)
        XCTAssertEqual(added.map(\.goalID), ["holiday", "car"], "Oldest first")
        XCTAssertEqual(receiver.receive(), 0, "Each is added once")
        XCTAssertEqual(added.count, 2)
    }
}
