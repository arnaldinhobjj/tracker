import Foundation
import SharedModels
import UIKit

/// Adds the money noted by the goal widget's button to the goals, when the app starts and each
/// time it comes to the front. Each deposit goes through the same path as the Shortcuts "Add money
/// to a goal" action, so it is saved, synced and shown on the widget like Add money in the app.
/// A deposit for a goal that is done or was deleted in the meantime is dropped.
@MainActor
final class GoalWidgetDepositReceiver {
    private static var current: GoalWidgetDepositReceiver?

    private let store: GoalWidgetDepositStore
    private let add: (GoalWidgetDeposit) -> Void
    private var observer: NSObjectProtocol?

    init(store: GoalWidgetDepositStore, add: @escaping (GoalWidgetDeposit) -> Void) {
        self.store = store
        self.add = add
    }

    /// After `GoalBudgetIntents.start`, which the deposits are saved through. Nothing in sample
    /// data or UI tests (no App Group store).
    static func start(in environment: AppEnvironment) {
        guard let store = environment.widgetPublisher.goalDeposits else { return }
        let receiver = GoalWidgetDepositReceiver(store: store) { deposit in
            _ = GoalBudgetIntents.current?.addMoney(Double(deposit.amountMinor) / 100, toGoalID: deposit.goalID)
        }
        current = receiver
        receiver.receive()
        receiver.observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in GoalWidgetDepositReceiver.current?.receive() }
        }
    }

    /// Adds every waiting deposit, oldest first, then forgets them. Returns how many there were.
    @discardableResult
    func receive() -> Int {
        let deposits = store.load().sorted { $0.date < $1.date }
        guard !deposits.isEmpty else { return 0 }
        // Forgotten first, so a deposit can't be added twice if anything below goes wrong.
        store.remove(ids: Set(deposits.map(\.id)))
        deposits.forEach(add)
        return deposits.count
    }
}
