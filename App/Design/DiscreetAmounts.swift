import SharedModels
import SwiftUI

/// "Hide amounts": the eye button on Today's toolbar swaps every amount on Today, the Insights
/// cards and stat tiles for "••••", for checking the app on a bus or showing someone a chart.
///
/// The choice is kept in `environment.defaults` (so "Delete all my data" turns it off) and
/// handed to every screen as the `hidesAmounts` environment value by `.discreetAmounts(defaults:)`
/// at the root. A screen shows an amount through one of:
///
/// - `.discreetAmount()` on a view that shows only an amount (a `Text`, usually): it becomes
///   "••••", read by VoiceOver as "Hidden amount". Put it before `.font(...)` so the dots take
///   the amount's font.
/// - `DiscreetText(line)` for a formatted line with amounts in it ("£120 left of £400").
/// - `DiscreetAmounts.money(minorUnits:hidden:)` for an amount inside a sentence, and
///   `DiscreetAmounts.spoken(_:)` for that sentence's VoiceOver label.
///
/// Widgets are not covered yet (they read their own snapshot).
enum DiscreetAmounts {
    /// The key in `environment.defaults`. Off when missing.
    static let defaultsKey = "privacy.hideAmounts"

    /// What an amount shows while amounts are hidden. One length for every amount, so the
    /// dots don't give away how big a number is.
    static let mask = "••••"

    /// Whether amounts are hidden in these defaults.
    static func isOn(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    /// An amount for display: the formatted amount, or the dots while hidden.
    static func money(minorUnits: Int, currencyCode: String = "GBP", hidden: Bool) -> String {
        hidden ? mask : MoneyFormatting.string(minorUnits: minorUnits, currencyCode: currencyCode)
    }

    /// An already formatted amount, or the dots while hidden.
    static func amount(_ formatted: String, hidden: Bool) -> String {
        hidden ? mask : formatted
    }

    /// The text with every amount of money in it ("£12.40", "-£3", "+€1,200.00", "US$5") swapped
    /// for the dots, for a line that was formatted before it reached the view.
    static func masked(_ text: String) -> String {
        text.replacing(amountPattern, with: mask)
    }

    /// An amount as `MoneyFormatting` writes it in en_GB: an optional sign, then either a symbol
    /// (with an optional prefix, as in "US$") or a three-letter code and the formatter's
    /// no-break space ("CHF 1,234.56", for currencies without a symbol in en_GB; an ordinary
    /// space doesn't count, so "ABC 7 days" stays), then digits with thousands commas and pence.
    nonisolated(unsafe) private static let amountPattern =
        /[+\-\u{2212}]?(?:[A-Z]{0,3}[£$€¥₹₩₪₦₱₫]|\b[A-Z]{3}[\u{00A0}\u{202F}])\s?\d[\d,]*(?:\.\d+)?/

    /// What VoiceOver says for an amount shown alone: the amount, or "Hidden amount".
    static func spokenAmount(_ formatted: String, hidden: Bool) -> String {
        hidden ? String(localized: "Hidden amount") : formatted
    }

    /// A sentence for VoiceOver, with every hidden amount in it read as "hidden amount" rather
    /// than "bullet bullet bullet bullet". Unchanged when nothing in it is hidden.
    static func spoken(_ text: String) -> String {
        guard text.contains(mask) else { return text }
        return text.replacingOccurrences(of: mask, with: String(localized: "hidden amount"))
    }

    /// A line for VoiceOver (an `accessibilityValue`, say) with its amounts read as "hidden
    /// amount" while hidden, and unchanged otherwise.
    static func spokenLine(_ text: String, hidden: Bool) -> String {
        hidden ? spoken(masked(text)) : text
    }
}

/// A line of text with amounts in it ("£120 left of £400"), already localised and formatted:
/// while amounts are hidden they show as "••••" and VoiceOver reads "hidden amount".
struct DiscreetText: View {
    private let text: String
    @Environment(\.hidesAmounts) private var hidesAmounts

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        if hidesAmounts {
            let masked = DiscreetAmounts.masked(text)
            Text(verbatim: masked)
                .accessibilityLabel(Text(verbatim: DiscreetAmounts.spoken(masked)))
        } else {
            Text(verbatim: text)
        }
    }
}

// MARK: - Environment

private struct HidesAmountsKey: EnvironmentKey {
    static var defaultValue: Bool { false }
}

private struct HidesAmountsToggleKey: EnvironmentKey {
    static var defaultValue: Binding<Bool>? { nil }
}

extension EnvironmentValues {
    /// Whether amounts are shown as "••••" (Today's eye button). Read it to hide an amount that
    /// isn't shown through `.discreetAmount()`.
    var hidesAmounts: Bool {
        get { self[HidesAmountsKey.self] }
        set { self[HidesAmountsKey.self] = newValue }
    }

    /// The stored setting, for the eye button. Nil outside `.discreetAmounts(defaults:)`.
    var hidesAmountsToggle: Binding<Bool>? {
        get { self[HidesAmountsToggleKey.self] }
        set { self[HidesAmountsToggleKey.self] = newValue }
    }
}

extension View {
    /// Reads "Hide amounts" from `defaults` and hands it to every screen below, following it when
    /// it changes (or is cleared by "Delete all my data"). Applied once, at the app's root.
    func discreetAmounts(defaults: UserDefaults) -> some View {
        modifier(DiscreetAmountsRootModifier(defaults: defaults))
    }

    /// Shows "••••" in place of this view while amounts are hidden; VoiceOver reads it as
    /// "Hidden amount". For a view that shows nothing but an amount. Apply it before `.font`,
    /// `.foregroundStyle` and the accessibility modifiers, so those reach the dots too.
    func discreetAmount() -> some View {
        modifier(DiscreetAmountModifier())
    }
}

private struct DiscreetAmountsRootModifier: ViewModifier {
    @AppStorage private var hidesAmounts: Bool

    init(defaults: UserDefaults) {
        _hidesAmounts = AppStorage(wrappedValue: false, DiscreetAmounts.defaultsKey, store: defaults)
    }

    func body(content: Content) -> some View {
        content
            .environment(\.hidesAmounts, hidesAmounts)
            .environment(\.hidesAmountsToggle, $hidesAmounts)
    }
}

private struct DiscreetAmountModifier: ViewModifier {
    @Environment(\.hidesAmounts) private var hidesAmounts

    func body(content: Content) -> some View {
        if hidesAmounts {
            Text(verbatim: DiscreetAmounts.mask)
                .lineLimit(1)
                .accessibilityLabel(Text("Hidden amount"))
        } else {
            content
        }
    }
}

/// The eye button on Today's toolbar: hides or shows amounts everywhere, kept across launches.
struct HideAmountsButton: View {
    @Environment(\.hidesAmountsToggle) private var toggle
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        if let toggle {
            Button {
                toggle.wrappedValue.toggle()
            } label: {
                Label(hidesAmounts ? "Show amounts" : "Hide amounts",
                      systemImage: hidesAmounts ? "eye.slash" : "eye")
            }
            .accessibilityIdentifier("hideAmounts")
            .accessibilityValue(hidesAmounts ? Text("Amounts hidden") : Text("Amounts shown"))
        }
    }
}
