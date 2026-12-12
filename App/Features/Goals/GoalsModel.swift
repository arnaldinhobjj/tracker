import Foundation
import Observation
import SharedModels

/// The savings goals screens' state: the goals in list order with their totals, and the changes
/// the screens make (create, edit, add money, delete).
///
/// Goals are read and written through the cloud sync service's repository, so every change is
/// uploaded at the next sync and a deletion reaches the account and the user's other devices.
/// Adding money gives a light haptic tap (a firmer one when it reaches the goal).
@MainActor
@Observable
final class GoalsModel {
    private(set) var overview = GoalsOverview([])
    /// Set when a change couldn't be saved; the screens show it as an alert.
    var error: UserFacingError?

    @ObservationIgnored private let repository: GoalRepository
    @ObservationIgnored private let afterChange: @MainActor () -> Void
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let feedback: @MainActor (FeedbackEvent) -> Void

    /// - Parameters:
    ///   - afterChange: Called after every saved change (the app asks for a cloud sync).
    ///   - feedback: Plays the haptic tap for adding money (tests record it instead).
    init(repository: GoalRepository, now: @escaping () -> Date = { Date() }, afterChange: @escaping @MainActor () -> Void = {},
         feedback: @escaping @MainActor (FeedbackEvent) -> Void = { Haptics.play($0) }) {
        self.repository = repository
        self.now = now
        self.afterChange = afterChange
        self.feedback = feedback
        reload()
    }

    convenience init(environment: AppEnvironment) {
        let coordinator = environment.coordinator
        self.init(repository: environment.cloudSync.goals, afterChange: { coordinator.schedule(.cloud) })
    }

    /// Reads the goals again (they also change when a sync pulls them from the account).
    func reload() {
        let latest = GoalsOverview(repository.goals(), now: now())
        if latest != overview { overview = latest }
    }

    func goal(id: String) -> SavingsGoal? {
        overview.goals.first { $0.id == id }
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
        let goal = repository.goal(id: original.id)?.applying(edited, editedFrom: original) ?? edited
        return write { try repository.save(goal, now: now()) }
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
        }
        return true
    }

    @discardableResult
    func delete(id: String) -> Bool {
        write { try repository.delete(id: id) }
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
