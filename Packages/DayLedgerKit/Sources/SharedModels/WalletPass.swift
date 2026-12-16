import Foundation

/// What the DayLedger Wallet pass shows (Settings → Apple Wallet): the budget used this month, or
/// one savings goal's progress, as a whole percentage. Never an amount, and never a goal's name
/// (goals sync end-to-end encrypted, and the pass is kept on DayLedger's server so Wallet can
/// fetch updates).
public enum WalletPassChoice: Hashable, Sendable {
    case budget
    case goal(id: String)

    /// Stored in `WalletPassSettings`: "budget" or "goal:<id>".
    public var rawValue: String {
        switch self {
        case .budget: "budget"
        case .goal(let id): "goal:" + id
        }
    }

    public init?(rawValue: String) {
        if rawValue == "budget" { self = .budget; return }
        guard rawValue.hasPrefix("goal:"), rawValue.count > 5 else { return nil }
        self = .goal(id: String(rawValue.dropFirst(5)))
    }
}

/// The body the app sends to the `wallet-pass` function.
public struct WalletPassContent: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case budget, goal }

    public var kind: Kind
    public var percent: Int

    public init(kind: Kind, percent: Int) {
        self.kind = kind
        self.percent = percent
    }

    /// The highest a budget pass shows (the server takes no more).
    public static let maxBudgetPercent = 999

    /// Spent across every budgeted category as a share of their budgets together (with rollover),
    /// rounded. Nil without budgets, or when the budgets add up to nothing.
    public static func budget(_ statuses: [BudgetStatus]) -> WalletPassContent? {
        let limit = statuses.reduce(0) { $0 + $1.limitMinor }
        guard !statuses.isEmpty, limit > 0 else { return nil }
        let spent = statuses.reduce(0) { $0 + max(0, $1.spentMinor) }
        let percent = Int((Double(spent) / Double(limit) * 100).rounded())
        return WalletPassContent(kind: .budget, percent: min(maxBudgetPercent, percent))
    }

    /// Saved as a share of the target, rounded down so 100% means reached. Nil without a target.
    public static func goal(_ goal: SavingsGoal) -> WalletPassContent? {
        guard goal.targetMinor > 0 else { return nil }
        let saved = min(max(0, goal.savedMinor), goal.targetMinor)
        return WalletPassContent(kind: .goal, percent: saved * 100 / goal.targetMinor)
    }

    /// The JSON body.
    public func body() throws -> Data { try JSONEncoder().encode(self) }
}
