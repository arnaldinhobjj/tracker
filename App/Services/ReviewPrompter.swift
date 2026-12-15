import Foundation
import SharedModels

/// What the app remembers about opens and past rating requests. Stored under its own key
/// (`ReviewPrompter.storageKey`), separate from `AppSettings`, so erasing data or resetting
/// settings never resets the yearly cap.
struct ReviewPromptState: Codable, Equatable, Sendable {
    /// The first time the app was opened with this feature.
    var firstOpen: Date?
    /// The last open that was counted (see `ReviewPromptPolicy.openGap`).
    var lastOpen: Date?
    var openCount = 0
    /// When a rating was asked for, oldest first. Only the last 365 days are kept.
    var askedAt: [Date] = []
    /// The "tenth open" moment has been used; it happens once.
    var askedForOpens = false
    /// The last finished month a rating was asked for (`FinishedMonth.key`), so one month asks once.
    var lastMonthAskedFor: String?
}

/// The good moment that justified asking.
enum ReviewMoment: Equatable, Sendable {
    /// The calendar month with this key ("2026-11") ended with spending within its budgets.
    case monthUnderBudget(String)
    /// The app has been opened ten times with a bank connected.
    case tenthOpen
}

/// The last finished calendar month, measured against the user's budgets.
struct FinishedMonth: Equatable, Sendable {
    /// "yyyy-MM" in the user's calendar.
    var key: String
    var end: Date
    /// Sum of the category budgets.
    var limitMinor: Int
    /// Spending in the budgeted categories.
    var spentMinor: Int

    /// Budgets were set, something was spent, and the total stayed within them.
    var isUnderBudget: Bool { limitMinor > 0 && spentMinor > 0 && spentMinor <= limitMinor }
}

/// What is true right now, gathered by the caller.
struct ReviewPromptContext: Equatable, Sendable {
    var hasConnectedBank: Bool
    /// An error is on screen (or about to be): never ask then.
    var isShowingError: Bool
    /// Nil without budgets or without a previous month.
    var finishedMonth: FinishedMonth?
}

/// Decides when to ask for an App Store rating. Pure: no clock, storage or StoreKit.
///
/// Rules:
/// - never on the first launch, and never while an error is showing;
/// - only after a good moment: last month finished within budget, or the tenth open with a
///   connected bank;
/// - each moment asks once, at most three times in any 365 days, and never twice within 30 days.
enum ReviewPromptPolicy {
    static let maxAsksPerWindow = 3
    static let window: TimeInterval = 365 * 24 * 60 * 60
    /// Two good moments close together still only ask once.
    static let minimumGap: TimeInterval = 30 * 24 * 60 * 60
    static let opensBeforeAsking = 10
    /// Coming back within this time is the same open (switching apps for a moment).
    static let openGap: TimeInterval = 30 * 60
    /// A month counts only if the app was in use for at least this long before it ended.
    static let minimumUseBeforeMonthEnd: TimeInterval = 14 * 24 * 60 * 60

    /// The state after the app became active at `now`.
    static func registeringOpen(_ state: ReviewPromptState, at now: Date) -> ReviewPromptState {
        var state = state
        if state.firstOpen == nil { state.firstOpen = now }
        if let last = state.lastOpen, now >= last, now.timeIntervalSince(last) < openGap {
            return state
        }
        state.lastOpen = now
        state.openCount += 1
        return state
    }

    /// The moment to ask for now, or nil when it isn't the time.
    static func moment(state: ReviewPromptState, context: ReviewPromptContext, now: Date) -> ReviewMoment? {
        guard state.openCount > 1, !context.isShowingError else { return nil }

        let recent = asks(in: state, before: now)
        guard recent.count < maxAsksPerWindow else { return nil }
        if let last = recent.max(), now.timeIntervalSince(last) < minimumGap { return nil }

        if let month = context.finishedMonth, month.isUnderBudget, month.key != state.lastMonthAskedFor,
           let firstOpen = state.firstOpen, month.end.timeIntervalSince(firstOpen) >= minimumUseBeforeMonthEnd {
            return .monthUnderBudget(month.key)
        }
        if context.hasConnectedBank, !state.askedForOpens, state.openCount >= opensBeforeAsking {
            return .tenthOpen
        }
        return nil
    }

    /// The state after asking for `moment` at `now`.
    static func recording(_ moment: ReviewMoment, in state: ReviewPromptState, at now: Date) -> ReviewPromptState {
        var state = state
        state.askedAt = asks(in: state, before: now) + [now]
        switch moment {
        case .monthUnderBudget(let key): state.lastMonthAskedFor = key
        case .tenthOpen: state.askedForOpens = true
        }
        return state
    }

    /// Requests in the 365 days up to `now`. Dates in the future (the clock was changed) still count.
    private static func asks(in state: ReviewPromptState, before now: Date) -> [Date] {
        state.askedAt.filter { now.timeIntervalSince($0) < window }
    }

    /// The calendar month before the one containing `now`, against `budgets`. Nil without budgets.
    static func finishedMonth(budgets: [SpendCategory: Int], now: Date, calendar: Calendar,
                              transactions: (_ start: Date, _ end: Date) -> [BankTransaction]) -> FinishedMonth? {
        let budgets = budgets.filter { $0.value > 0 }
        guard !budgets.isEmpty else { return nil }
        let current = SpendingInsights.month(containing: now, calendar: calendar)
        guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: current.start) else { return nil }
        let month = SpendingInsights.month(containing: dayBefore, calendar: calendar)
        let spending = SpendingInsights.byCategory(transactions(month.start, month.end))
        let rollover = BudgetRollover.carries(budgets: budgets, into: month, calendar: calendar, transactions: transactions)
        guard let summary = BudgetSummary(BudgetCalculator.statuses(budgets: budgets, spending: spending, rollover: rollover)) else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: month.start)
        let key = String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
        return FinishedMonth(key: key, end: month.end, limitMinor: summary.limitMinor, spentMinor: summary.spentMinor)
    }
}

/// Keeps `ReviewPromptState` in `UserDefaults` and applies `ReviewPromptPolicy`. The view that
/// owns it shows the system rating sheet when `takeMoment` returns a moment.
@MainActor
final class ReviewPrompter {
    static let storageKey = "reviewPrompter.state"

    private let defaults: UserDefaults
    private let now: () -> Date

    init(defaults: UserDefaults, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
    }

    private(set) var state: ReviewPromptState {
        get {
            guard let data = defaults.data(forKey: Self.storageKey),
                  let state = try? JSONDecoder().decode(ReviewPromptState.self, from: data) else {
                return ReviewPromptState()
            }
            return state
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }

    /// Call when the app becomes active.
    func registerOpen() {
        state = ReviewPromptPolicy.registeringOpen(state, at: now())
    }

    /// The moment to ask for now, if any. Returning one counts as having asked.
    func takeMoment(_ context: ReviewPromptContext) -> ReviewMoment? {
        let current = now()
        let state = self.state
        guard let moment = ReviewPromptPolicy.moment(state: state, context: context, now: current) else { return nil }
        self.state = ReviewPromptPolicy.recording(moment, in: state, at: current)
        return moment
    }
}
