import Foundation

/// The two ways to pay for DayLedger Pro. Both are in the App Store subscription group
/// "DayLedger Pro", unlock the same things and start with the same one-week free trial.
public enum ProPlan: String, CaseIterable, Sendable {
    case monthly
    case yearly

    /// The App Store product identifier (also what the backend accepts as Pro).
    public var productID: String {
        switch self {
        case .monthly: return "app.dayledger.pro.monthly"
        case .yearly: return "app.dayledger.pro.yearly"
        }
    }

    public init?(productID: String) {
        guard let plan = Self.allCases.first(where: { $0.productID == productID }) else { return nil }
        self = plan
    }

    public static var allProductIDs: [String] { allCases.map(\.productID) }

    /// The plan the paywall selects first: the yearly one when the App Store offers it.
    public static func preferred(among available: some Collection<ProPlan>) -> ProPlan? {
        if available.contains(.yearly) { return .yearly }
        return available.first
    }

    /// What twelve monthly payments cost.
    public static func yearOfMonthlyPayments(monthlyPrice: Decimal) -> Decimal {
        monthlyPrice * 12
    }

    /// The yearly price spread over twelve months, unrounded (format it as currency to show it).
    public static func monthlyEquivalent(yearlyPrice: Decimal) -> Decimal {
        yearlyPrice / 12
    }

    /// How much cheaper a year on the yearly plan is than twelve monthly payments, as a whole
    /// percentage rounded down (never overstated). Nil when the yearly plan saves nothing or a
    /// price is missing, so no saving is shown.
    public static func yearlySavingPercent(monthlyPrice: Decimal, yearlyPrice: Decimal) -> Int? {
        guard monthlyPrice > 0, yearlyPrice > 0 else { return nil }
        let twelveMonths = yearOfMonthlyPayments(monthlyPrice: monthlyPrice)
        guard yearlyPrice < twelveMonths else { return nil }
        var fraction = (twelveMonths - yearlyPrice) / twelveMonths * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &fraction, 0, .down)
        let percent = NSDecimalNumber(decimal: rounded).intValue
        return percent > 0 ? percent : nil
    }
}
