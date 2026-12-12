import Observation
import SharedModels
import UIKit

/// A light haptic tap for a few key moments (`FeedbackEvent`): a category changed, money put
/// towards a goal, budgets saved.
///
/// A tap isn't motion, so Reduce Motion doesn't silence it. The iPhone's own Sounds & Haptics →
/// System Haptics switch does: UIKit's feedback generators follow it.
@MainActor
enum Haptics {
    /// What plays a tap. Tests swap it to see which taps were asked for.
    static var player: @MainActor (FeedbackEvent) -> Void = { Haptics.playOnDevice($0) }
    /// Taps played lately (tests start it afresh).
    static var throttle = FeedbackThrottle()

    /// Plays the tap for `event`, unless the same one just played (many rows changing at once).
    static func play(_ event: FeedbackEvent, now: Date = Date()) {
        guard throttle.shouldPlay(event, at: now) else { return }
        player(event)
    }

    private static func playOnDevice(_ event: FeedbackEvent) {
        switch event {
        case .categoryChanged:
            UISelectionFeedbackGenerator().selectionChanged()
        case .moneyAdded, .budgetSaved:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .goalReached:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

/// Taps when the user saves their budgets.
///
/// Budgets are kept on this iPhone only (they don't sync), and after launch only the budget
/// editor's Save changes them, or "Erase all data" clears them (which stays silent). So a change
/// to the setting is a save, wherever the editor lives.
@MainActor
enum BudgetSavedFeedback {
    static func start(in environment: AppEnvironment) {
        // On the next turn: sample data fills in its budgets straight after building its
        // environment, and that isn't the user saving.
        Task { @MainActor [weak environment] in
            guard let environment else { return }
            BudgetSavedFeedback.watch(environment.settings)
        }
    }

    private static func watch(_ settings: AppSettings) {
        withObservationTracking {
            _ = settings.categoryBudgets
        } onChange: { [weak settings] in
            // Called before the change is stored: read the new budgets on the next turn.
            Task { @MainActor [weak settings] in
                guard let settings else { return }
                if let event = FeedbackEvent.budgetsSaved(settings.categoryBudgets) {
                    Haptics.play(event)
                }
                BudgetSavedFeedback.watch(settings)
            }
        }
    }
}
