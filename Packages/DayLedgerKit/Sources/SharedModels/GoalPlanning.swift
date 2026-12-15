import Foundation

// The arithmetic and rules behind the savings goals screens: what a goal's state is, what the
// goal form accepts, what adding money does, and the order and totals of the goals list.

// MARK: - Amounts

public enum GoalAmount {
    /// The largest amount a goal takes: £1 billion. Keeps sums of goals far from overflowing.
    public static let maximumMinor = 100_000_000_000

    /// Parses an amount typed by the user ("150", "£150", "12.50", "1,200") into minor units.
    /// Nil when it isn't an amount, is negative, or is more than `maximumMinor`. Zero ("0", "0.00")
    /// is only accepted with `allowingZero`.
    public static func minorUnits(fromTyped text: String, allowingZero: Bool = false) -> Int? {
        if let amount = BudgetCalculator.minorUnits(fromTyped: text) {
            return amount <= maximumMinor ? amount : nil
        }
        guard allowingZero else { return nil }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespaces)
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), !parts[0].isEmpty, parts.allSatisfy({ $0.allSatisfy { $0 == "0" } }),
              parts.count == 1 || (1...2).contains(parts[1].count) else { return nil }
        return 0
    }

    /// The text to put in an amount field: 15000 -> "150", 1250 -> "12.50". Empty for nothing.
    public static func typedText(forMinorUnits minorUnits: Int) -> String {
        guard minorUnits > 0 else { return "" }
        let pounds = minorUnits / 100
        let pence = minorUnits % 100
        return pence == 0 ? String(pounds) : "\(pounds).\(pence < 10 ? "0" : "")\(pence)"
    }
}

// MARK: - Adding money

extension SavingsGoal {
    /// The goal after putting `amountMinor` more aside. Nothing changes for an amount that isn't
    /// positive; the saved amount never passes `GoalAmount.maximumMinor`.
    public func adding(_ amountMinor: Int) -> SavingsGoal {
        guard amountMinor > 0 else { return self }
        var goal = self
        let saved = max(0, savedMinor)
        goal.savedMinor = saved >= GoalAmount.maximumMinor - amountMinor ? GoalAmount.maximumMinor : saved + amountMinor
        return goal
    }
}

// MARK: - Editing

extension SavingsGoal {
    /// This goal (the latest stored copy) with only the fields the user changed in the form:
    /// those that differ between `original` (what the form opened with) and `edited` (what it
    /// was saved as). A change that arrived meanwhile, such as money added on another device,
    /// is kept unless the user changed that same field.
    public func applying(_ edited: SavingsGoal, editedFrom original: SavingsGoal) -> SavingsGoal {
        var goal = self
        if edited.name != original.name { goal.name = edited.name }
        if edited.targetMinor != original.targetMinor { goal.targetMinor = edited.targetMinor }
        if edited.savedMinor != original.savedMinor { goal.savedMinor = edited.savedMinor }
        if edited.targetDate != original.targetDate { goal.targetDate = edited.targetDate }
        return goal
    }
}

// MARK: - Status

/// Where a goal stands, for the line under its name.
public enum GoalStatus: Equatable, Sendable {
    /// The target is saved.
    case reached
    /// The target date has passed with this much still to save.
    case overdue(remainingMinor: Int)
    /// Saving this much a month reaches the target by the target date, `months` months away.
    case monthly(amountMinor: Int, months: Int)
    /// No target date: this much is still to save.
    case open(remainingMinor: Int)
}

extension SavingsGoal {
    public func status(now: Date = Date(), calendar: Calendar = .current) -> GoalStatus {
        if isReached { return .reached }
        if isOverdue(now: now, calendar: calendar) { return .overdue(remainingMinor: remainingMinor) }
        if let amount = monthlyAmountNeededMinor(now: now, calendar: calendar),
           let months = monthsRemaining(now: now, calendar: calendar) {
            return .monthly(amountMinor: amount, months: months)
        }
        return .open(remainingMinor: remainingMinor)
    }
}

// MARK: - The goal form

/// What is typed into the goal form, for a new goal or an existing one.
public struct GoalDraft: Equatable, Sendable {
    /// The longest name a goal takes.
    public static let maximumNameLength = 60

    public var name: String
    /// The target, as typed.
    public var targetText: String
    /// What is already put aside, as typed. Empty counts as nothing.
    public var savedText: String
    public var hasTargetDate: Bool
    /// Used only when `hasTargetDate` is on.
    public var targetDate: Date

    public enum Problem: Hashable, Sendable {
        /// The name is empty.
        case nameMissing
        /// The target isn't an amount above zero.
        case targetInvalid
        /// The saved amount is typed but isn't an amount.
        case savedInvalid
    }

    /// An empty form. `suggestedDate` is what the date picker starts on if a target date is switched on.
    public init(suggestedDate: Date) {
        name = ""
        targetText = ""
        savedText = ""
        hasTargetDate = false
        targetDate = suggestedDate
    }

    /// The form filled in from an existing goal.
    public init(goal: SavingsGoal, suggestedDate: Date) {
        name = goal.name
        targetText = GoalAmount.typedText(forMinorUnits: goal.targetMinor)
        savedText = GoalAmount.typedText(forMinorUnits: goal.savedMinor)
        hasTargetDate = goal.targetDate != nil
        targetDate = goal.targetDate ?? suggestedDate
    }

    /// The date a new goal's picker starts on: six months from today.
    public static func suggestedDate(now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .month, value: 6, to: today) ?? today
    }

    /// The name without surrounding spaces, cut to `maximumNameLength`.
    public var trimmedName: String {
        String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumNameLength))
            .trimmingCharacters(in: .whitespaces)
    }

    public var targetMinor: Int? {
        GoalAmount.minorUnits(fromTyped: targetText)
    }

    /// Nil when something is typed that isn't an amount.
    public var savedMinor: Int? {
        savedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? 0 : GoalAmount.minorUnits(fromTyped: savedText, allowingZero: true)
    }

    /// What stops the form from being saved. Empty when it can be.
    public var problems: Set<Problem> {
        var problems: Set<Problem> = []
        if trimmedName.isEmpty { problems.insert(.nameMissing) }
        if targetMinor == nil { problems.insert(.targetInvalid) }
        if savedMinor == nil { problems.insert(.savedInvalid) }
        return problems
    }

    public var isValid: Bool { problems.isEmpty }

    /// True when a field holds something that is wrong, as opposed to still being empty: only
    /// then does the form show a warning under it.
    public func showsWarning(for problem: Problem) -> Bool {
        switch problem {
        case .nameMissing: false
        case .targetInvalid: !targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && targetMinor == nil
        case .savedInvalid: savedMinor == nil
        }
    }

    /// The goal this form describes, keeping `id` when an existing goal is edited. The target date
    /// is stored as the start of its day. Nil while the form has problems.
    public func goal(id: String = UUID().uuidString, calendar: Calendar = .current) -> SavingsGoal? {
        guard let targetMinor, let savedMinor, !trimmedName.isEmpty else { return nil }
        return SavingsGoal(id: id, name: trimmedName, targetMinor: targetMinor, savedMinor: savedMinor,
                           targetDate: hasTargetDate ? calendar.startOfDay(for: targetDate) : nil)
    }
}

// MARK: - The list

/// The goals in the order they are listed, with their totals.
public struct GoalsOverview: Equatable, Sendable {
    /// Goals still being saved for first (soonest target date first, overdue ones therefore at
    /// the top, then those without a date by name), reached goals last.
    /// Done goals (see `CompletedGoals`) are not among them, nor in the totals.
    public var goals: [SavingsGoal]
    /// The goals marked as done, most recently done first.
    public var completed: [CompletedGoal]
    /// Put aside across every goal. Each goal counts up to its target.
    public var savedMinor: Int
    /// What every goal costs together.
    public var targetMinor: Int
    public var reachedCount: Int
    /// What the goals with a target date need a month together. 0 when none does.
    public var monthlyNeededMinor: Int

    /// - Parameter completed: The goals marked as done. A mark counts only while its goal is reached.
    public init(_ allGoals: [SavingsGoal], completed marks: CompletedGoals = CompletedGoals(),
                now: Date = Date(), calendar: Calendar = .current) {
        let goals = allGoals.filter { !marks.isDone($0) }
        completed = allGoals.compactMap { goal in
            marks.isDone(goal) ? marks.date(for: goal.id).map { CompletedGoal(goal: goal, completedAt: $0) } : nil
        }
        .sorted { $0.completedAt != $1.completedAt ? $0.completedAt > $1.completedAt : $0.id < $1.id }
        self.goals = Self.ordered(goals)
        savedMinor = goals.reduce(0) { $0 + min(max(0, $1.savedMinor), max(0, $1.targetMinor)) }
        targetMinor = goals.reduce(0) { $0 + max(0, $1.targetMinor) }
        reachedCount = goals.filter(\.isReached).count
        monthlyNeededMinor = goals.reduce(0) { $0 + ($1.monthlyAmountNeededMinor(now: now, calendar: calendar) ?? 0) }
    }

    /// No goal being saved for (done goals don't count).
    public var isEmpty: Bool { goals.isEmpty }

    /// No goal at all, being saved for or done.
    public var hasNoGoals: Bool { goals.isEmpty && completed.isEmpty }

    /// Saved as a share of all targets, from 0 to 1.
    public var fraction: Double {
        guard targetMinor > 0 else { return 0 }
        return min(1, Double(savedMinor) / Double(targetMinor))
    }

    /// Still to save across every goal.
    public var remainingMinor: Int { max(0, targetMinor - savedMinor) }

    /// The first goals for the Insights card, and how many more the list holds.
    public func preview(limit: Int = InsightsCards.previewLimit) -> CardPreview<SavingsGoal> {
        InsightsCards.preview(goals, limit: limit)
    }

    static func ordered(_ goals: [SavingsGoal]) -> [SavingsGoal] {
        goals.sorted { first, second in
            if first.isReached != second.isReached { return !first.isReached }
            if !first.isReached {
                switch (first.targetDate, second.targetDate) {
                case let (a?, b?) where a != b: return a < b
                case (.some, .none): return true
                case (.none, .some): return false
                default: break
                }
            }
            let names = first.name.localizedCaseInsensitiveCompare(second.name)
            return names == .orderedSame ? first.id < second.id : names == .orderedAscending
        }
    }
}

// MARK: - Done goals

/// The goals the user marked as done once they reached them, with the day they did. Done goals
/// leave the list's main section and the Goals card for a Completed section.
///
/// Kept in the app's preferences (`environment.defaults`, emptied by "Delete all my data") rather
/// than with the goal itself, so the goal store's schema and the synced goal stay as they are.
/// The mark is therefore on this device only.
public struct CompletedGoals: Equatable, Sendable {
    public static let defaultsKey = "goals.completedDates"

    /// Goal id to the moment it was marked as done.
    public private(set) var dates: [String: Date]

    public init(_ dates: [String: Date] = [:]) {
        self.dates = dates
    }

    /// The marks stored in `defaults`; none when nothing (or something unreadable) is stored.
    public init(defaults: UserDefaults) {
        let stored = defaults.dictionary(forKey: Self.defaultsKey) as? [String: Double] ?? [:]
        dates = stored.mapValues { Date(timeIntervalSince1970: $0) }
    }

    /// Stores the marks in `defaults`, removing the key when there are none.
    public func save(to defaults: UserDefaults) {
        if dates.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(dates.mapValues(\.timeIntervalSince1970), forKey: Self.defaultsKey)
        }
    }

    /// When the goal was marked as done. Nil while it isn't.
    public func date(for id: String) -> Date? { dates[id] }

    /// Marks the goal as done at `date`. Only a reached goal can be: false (and no change) otherwise.
    @discardableResult
    public mutating func markDone(_ goal: SavingsGoal, at date: Date) -> Bool {
        guard goal.isReached else { return false }
        dates[goal.id] = date
        return true
    }

    /// Takes the mark off (the user moved it back, or deleted the goal).
    public mutating func remove(id: String) {
        dates[id] = nil
    }

    /// Drops marks for goals that are gone, or no longer reached (the target was raised, or the
    /// saved amount lowered, after the goal was marked). Such a goal goes back to being saved for.
    public mutating func keepOnlyReached(in goals: [SavingsGoal]) {
        let reached = Set(goals.filter(\.isReached).map(\.id))
        dates = dates.filter { reached.contains($0.key) }
    }

    /// True when the goal counts as done: marked, and still reached.
    public func isDone(_ goal: SavingsGoal) -> Bool {
        goal.isReached && dates[goal.id] != nil
    }
}

/// A goal the user marked as done, with the day they did.
public struct CompletedGoal: Equatable, Sendable, Identifiable {
    public var goal: SavingsGoal
    public var completedAt: Date
    public var id: String { goal.id }

    public init(goal: SavingsGoal, completedAt: Date) {
        self.goal = goal
        self.completedAt = completedAt
    }
}
