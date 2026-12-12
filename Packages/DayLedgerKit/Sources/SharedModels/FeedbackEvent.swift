import Foundation

/// The few moments DayLedger answers with a light haptic tap: a category changed, money put
/// towards a goal (or a goal reached by it), budgets saved.
///
/// These are the rules for when each plays. How it feels on the phone is the app's business.
public enum FeedbackEvent: String, Sendable, CaseIterable {
    case categoryChanged
    case moneyAdded
    case goalReached
    case budgetSaved

    /// A transaction's chosen category changed: the user picked one, or put it back to the
    /// automatic one. Nil when nothing changed.
    public static func categoryChange(from old: SpendCategory?, to new: SpendCategory?) -> FeedbackEvent? {
        old == new ? nil : .categoryChanged
    }

    /// Money went into a goal: `goalReached` when it took the goal to its target, otherwise
    /// `moneyAdded`. Nil when the saved amount didn't go up.
    public static func moneyAdded(before: SavingsGoal, after: SavingsGoal) -> FeedbackEvent? {
        guard after.savedMinor > before.savedMinor else { return nil }
        return !before.isReached && after.isReached ? .goalReached : .moneyAdded
    }

    /// Budgets were saved. Nil when they were all cleared, which is also what "Erase all data"
    /// does: that stays silent.
    public static func budgetsSaved(_ budgets: [SpendCategory: Int]) -> FeedbackEvent? {
        budgets.isEmpty ? nil : .budgetSaved
    }
}

/// Turns a burst of the same feedback into one tap. Changing the category of every payment from
/// a merchant updates many rows at once, and each would otherwise ask for its own tap.
public struct FeedbackThrottle: Sendable {
    /// How long after one tap the same kind of tap is skipped.
    public var interval: TimeInterval
    private var lastPlayed: [FeedbackEvent: Date] = [:]

    public init(interval: TimeInterval = 0.4) {
        self.interval = interval
    }

    /// Whether to play `event` now. Records it when the answer is yes.
    public mutating func shouldPlay(_ event: FeedbackEvent, at now: Date) -> Bool {
        if let last = lastPlayed[event], now >= last, now.timeIntervalSince(last) < interval {
            return false
        }
        lastPlayed[event] = now
        return true
    }
}
