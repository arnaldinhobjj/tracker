import Foundation

/// Something the user is saving towards: a name, how much it takes, how much is put aside so far
/// and, optionally, the day it should be reached by. Amounts are in minor units (pence).
public struct SavingsGoal: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// What the goal costs.
    public var targetMinor: Int
    /// What is put aside so far.
    public var savedMinor: Int
    /// The day the goal should be reached by. Nil: no deadline.
    public var targetDate: Date?

    public init(id: String = UUID().uuidString, name: String, targetMinor: Int, savedMinor: Int = 0, targetDate: Date? = nil) {
        self.id = id
        self.name = name
        self.targetMinor = targetMinor
        self.savedMinor = savedMinor
        self.targetDate = targetDate
    }

    // MARK: - Progress

    /// Saved as a share of the target, from 0 to 1 (0 without a target; 1 once reached, also
    /// when more than the target is saved).
    public var fraction: Double {
        guard targetMinor > 0 else { return 0 }
        return min(1, Double(max(0, savedMinor)) / Double(targetMinor))
    }

    /// Still to save; 0 once the goal is reached.
    public var remainingMinor: Int {
        max(0, targetMinor - max(0, savedMinor))
    }

    /// True once the target is saved. A goal without a target is never reached.
    public var isReached: Bool {
        targetMinor > 0 && savedMinor >= targetMinor
    }

    // MARK: - Amount per month

    /// The target date has passed and the goal isn't reached. The target date itself still counts
    /// as in time.
    public func isOverdue(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let targetDate, !isReached else { return false }
        return calendar.startOfDay(for: targetDate) < calendar.startOfDay(for: now)
    }

    /// Months left to save in, counting a started month as a whole one and never fewer than 1
    /// (11 Dec to 11 Mar is 3; to 12 Mar is 4; to tomorrow is 1). Nil without a target date, or
    /// when it has passed.
    public func monthsRemaining(now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let targetDate else { return nil }
        let today = calendar.startOfDay(for: now)
        let deadline = calendar.startOfDay(for: targetDate)
        guard deadline >= today else { return nil }
        let left = calendar.dateComponents([.month, .day], from: today, to: deadline)
        let months = (left.month ?? 0) + ((left.day ?? 0) > 0 ? 1 : 0)
        return max(1, months)
    }

    /// What to put aside each month to reach the target by the target date, rounded up to the
    /// penny so that saving it every month gets there. Nil without a target date, once the goal
    /// is reached, or when the target date has passed.
    public func monthlyAmountNeededMinor(now: Date = Date(), calendar: Calendar = .current) -> Int? {
        let remaining = remainingMinor
        guard remaining > 0, let months = monthsRemaining(now: now, calendar: calendar) else { return nil }
        return (remaining + months - 1) / months
    }
}
