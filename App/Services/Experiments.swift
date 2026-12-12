import AccountKit
import Foundation

/// One of the two paywalls being compared. Each install is put in one of them at random the first
/// time it is needed and keeps it.
enum PaywallVariant: String, CaseIterable, Sendable {
    /// The paywall as it was before the experiment: "DayLedger Pro", yearly plan listed first.
    case a
    /// A headline about what Pro does for the user, monthly plan listed first.
    case b

    /// The paywall's headline for someone who hasn't subscribed before. Returning subscribers
    /// always see the win-back wording instead.
    var headline: String {
        switch self {
        case .a: return String(localized: "DayLedger Pro")
        case .b: return String(localized: "Keep your ledger safe on every device")
        }
    }

    var subtitle: String {
        switch self {
        case .a:
            return String(localized: "Your ledger on every device, end-to-end encrypted, plus AI suggestions. Everything else stays free.")
        case .b:
            return String(localized: "Encrypted sync and backup so only you can read it, plus AI suggestions. Everything else stays free.")
        }
    }

    /// The plans in the order the paywall lists them, top first. Plans that aren't on sale are
    /// left out; the order of the others doesn't depend on which are.
    func planOrder(_ available: [ProPlan]) -> [ProPlan] {
        let order: [ProPlan] = self == .a ? [.yearly, .monthly] : [.monthly, .yearly]
        return order.filter(available.contains)
    }
}

/// The experiments this install takes part in. Only the paywall today.
///
/// The variant is kept in the app's preferences on this device. It is never sent anywhere by
/// itself: the opt-in usage counts (`UsageCounts`) attach it to the "paywall shown" and "trial
/// started" steps, and only when the user has switched the counts on. Wiping the preferences
/// ("Delete all my data") forgets it, so the install is put in a variant again afterwards.
@MainActor
final class Experiments {
    /// The running app's instance (set by `UsageCounts.start(in:)`, which records the results).
    static var current: Experiments?

    enum Keys {
        static let paywall = "experiments.paywallVariant"
    }

    private let defaults: UserDefaults
    /// Fixed variant for UI tests and sample data, which must look the same on every run and
    /// must not take a place in the experiment.
    private let fixedPaywall: PaywallVariant?
    private let pick: () -> PaywallVariant

    init(defaults: UserDefaults,
         fixedPaywall: PaywallVariant? = nil,
         pick: @escaping () -> PaywallVariant = { PaywallVariant.allCases.randomElement() ?? .a }) {
        self.defaults = defaults
        self.fixedPaywall = fixedPaywall
        self.pick = pick
    }

    /// This install's paywall: drawn at random on first use, the same ever after.
    var paywallVariant: PaywallVariant {
        if let fixedPaywall { return fixedPaywall }
        if let stored = defaults.string(forKey: Keys.paywall).flatMap(PaywallVariant.init(rawValue:)) {
            return stored
        }
        let variant = pick()
        defaults.set(variant.rawValue, forKey: Keys.paywall)
        return variant
    }

    /// The variant to record with the usage counts: nil when this install isn't in the experiment.
    var recordedPaywallVariant: PaywallVariant? {
        fixedPaywall == nil ? paywallVariant : nil
    }

    /// UI tests and sample data always see variant A and record none.
    static func make(defaults: UserDefaults, isUITesting: Bool) -> Experiments {
        isUITesting ? Experiments(defaults: defaults, fixedPaywall: .a) : Experiments(defaults: defaults)
    }
}
