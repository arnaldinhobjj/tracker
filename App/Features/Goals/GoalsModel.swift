import Foundation
import Observation
import SharedModels

/// The savings goals screens' state: the goals in list order with their totals, and the changes
/// the screens make (create, edit, add money, delete).
///
/// Goals are read and written through the cloud sync service's repository, so every change is
/// uploaded at the next sync and a deletion reaches the account and the user's other devices.
/// Adding money gives a light haptic tap (a firmer one when it reaches the goal). A reached goal
/// can be marked as done, which moves it to the Completed section (the mark is kept in the app's
/// preferences, on this device: see `CompletedGoals`).
@MainActor
@Observable
final class GoalsModel {
    private(set) var overview = GoalsOverview([])
    /// Set when a change couldn't be saved; the screens show it as an alert.
    var error: UserFacingError?
    /// The goal that money (or an edit) has just taken to its target, so its page can celebrate.
    /// The page sets it back to nil once it has.
    var justReachedGoalID: String?

    @ObservationIgnored private let repository: GoalRepository
    @ObservationIgnored private let afterChange: @MainActor () -> Void
    @ObservationIgnored private let afterMarksChange: @MainActor () -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let feedback: @MainActor (FeedbackEvent) -> Void
    @ObservationIgnored private let defaults: UserDefaults

    /// - Parameters:
    ///   - afterChange: Called after every saved change (the app asks for a cloud sync).
    ///   - afterMarksChange: Called after a goal is marked as done or moved back (local only, so no
    ///     sync; the app updates the goal widget).
    ///   - feedback: Plays the haptic tap for adding money (tests record it instead).
    ///   - defaults: Where the done marks are kept (`environment.defaults` in the app).
    init(repository: GoalRepository, defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() },
         afterChange: @escaping @MainActor () -> Void = {},
         afterMarksChange: @escaping @MainActor () -> Void = {},
         feedback: @escaping @MainActor (FeedbackEvent) -> Void = { Haptics.play($0) }) {
        self.repository = repository
        self.defaults = defaults
        self.now = now
        self.afterChange = afterChange
        self.afterMarksChange = afterMarksChange
        self.feedback = feedback
        reload()
    }

    convenience init(environment: AppEnvironment) {
        let coordinator = environment.coordinator
        self.init(repository: environment.cloudSync.goals, defaults: environment.defaults,
                  afterChange: { [widgets = environment.widgetPublisher] in coordinator.schedule(.cloud); widgets.publishGoals() },
                  afterMarksChange: { [widgets = environment.widgetPublisher] in widgets.publishGoals() })
    }

    /// Reads the goals again (they also change when a sync pulls them from the account).
    func reload() {
        let goals = repository.goals()
        // A done goal edited below its target (here or on another device) or deleted is no longer
        // done: drop its mark for good, so reaching the target again doesn't bring the old date back.
        var marks = CompletedGoals(defaults: defaults)
        let before = marks
        marks.keepOnlyReached(in: goals)
        if marks != before { marks.save(to: defaults) }
        let latest = GoalsOverview(goals, completed: marks, now: now())
        if latest != overview { overview = latest }
    }

    /// The goal, being saved for or done.
    func goal(id: String) -> SavingsGoal? {
        overview.goals.first { $0.id == id } ?? overview.completed.first { $0.id == id }?.goal
    }

    /// When the goal was marked as done. Nil while it is still being saved for.
    func completedDate(id: String) -> Date? {
        overview.completed.first { $0.id == id }?.completedAt
    }

    /// Marks a reached goal as done today: it moves to the Completed section and off the Goals card.
    /// False when the goal is gone or isn't reached (another device may have changed it).
    @discardableResult
    func markDone(id: String) -> Bool {
        guard let goal = repository.goal(id: id) else {
            reload()
            return false
        }
        var marks = CompletedGoals(defaults: defaults)
        guard marks.markDone(goal, at: now()) else {
            reload()
            return false
        }
        marks.save(to: defaults)
        if justReachedGoalID == id { justReachedGoalID = nil }
        reload()
        afterMarksChange()
        return true
    }

    /// Moves a done goal back to the goals being saved for.
    func moveBack(id: String) {
        forgetDone(id: id)
        reload()
        afterMarksChange()
    }

    private func forgetDone(id: String) {
        var marks = CompletedGoals(defaults: defaults)
        guard marks.date(for: id) != nil else { return }
        marks.remove(id: id)
        marks.save(to: defaults)
    }

    /// Saves the form as a new goal, or as an edit of `original` (the goal the form opened with).
    /// An edit changes only the fields the user changed, on top of the stored goal as it is now,
    /// so money added on another device while the form was open isn't undone. False when the form
    /// has problems or the goal couldn't be saved.
    @discardableResult
    func save(_ draft: GoalDraft, editing original: SavingsGoal? = nil) -> Bool {
        guard let original else {
            guard let goal = draft.goal() else { return false }
            return write { try repository.save(goal, now: now()) }
        }
        guard let edited = draft.goal(id: original.id) else { return false }
        // Deleted meanwhile (on another device): saving the form brings it back as edited.
        let stored = repository.goal(id: original.id)
        let goal = stored?.applying(edited, editedFrom: original) ?? edited
        // No longer reached (target raised, saved lowered): it's being saved for again. The mark
        // is dropped by the reload after a successful save, and kept if the save fails.
        guard write({ try repository.save(goal, now: now()) }) else { return false }
        if !(stored ?? original).isReached, goal.isReached { justReachedGoalID = goal.id }
        return true
    }

    /// Puts `amountMinor` more aside for the goal. False when the amount isn't positive, the goal
    /// is gone (deleted on another device) or it couldn't be saved.
    @discardableResult
    func addMoney(_ amountMinor: Int, to id: String) -> Bool {
        // Read the stored goal, not the listed one: a sync may have changed it since.
        guard amountMinor > 0, let goal = repository.goal(id: id) else {
            reload()
            return false
        }
        let after = goal.adding(amountMinor)
        guard write({ try repository.save(after, now: now()) }) else { return false }
        if let event = FeedbackEvent.moneyAdded(before: goal, after: after) {
            feedback(event)
            if event == .goalReached { justReachedGoalID = id }
        }
        return true
    }

    @discardableResult
    func delete(id: String) -> Bool {
        write {
            try repository.delete(id: id)
            forgetDone(id: id)
        }
    }

    private func write(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            reload()
            afterChange()
            return true
        } catch {
            reload()
            self.error = UserFacingError(
                title: String(localized: "Couldn't save your goals"),
                message: String(localized: "Nothing was changed. Try again."))
            return false
        }
    }
}
