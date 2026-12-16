import SwiftUI

/// A small card showing one number with its name: "Spent today, £42.10". An amount shows as
/// "••••" while amounts are hidden (Today's eye button); pass `isAmount: false` for a count.
///
/// ```swift
/// StatTile("Spent today", value: amount, systemImage: "sterlingsign.circle",
///          detail: .init("£8 more than usual", tone: .warning, systemImage: "arrow.up.right"))
/// ```
///
/// VoiceOver reads the tile as one element: the title as its label, then the value and detail.
/// At accessibility text sizes the icon moves above the text and nothing is cut off. When the
/// value changes its digits roll to the new one (not with Reduce Motion).
struct StatTile: View {
    /// A line under the value, such as a comparison with last month.
    ///
    /// The tone only colours the line. The text itself must say whether the news is good or bad,
    /// because colour and the arrow are not read out and not everyone can tell the colours apart.
    struct Detail {
        let text: Text
        let tone: Design.Tone
        let systemImage: String?
        /// The line as given to `init(verbatim:)`, so amounts in it can be hidden.
        let verbatimString: String?

        /// - Parameters:
        ///   - key: The localised line, for example "£8 more than usual".
        ///   - systemImage: An optional decorative SF Symbol, such as "arrow.up.right".
        init(_ key: LocalizedStringKey, tone: Design.Tone = .neutral, systemImage: String? = nil) {
            self.init(text: Text(key), verbatimString: nil, tone: tone, systemImage: systemImage)
        }

        /// A line that is already localised or formatted. While amounts are hidden, the amounts in
        /// it show as "••••".
        init(verbatim string: some StringProtocol, tone: Design.Tone = .neutral, systemImage: String? = nil) {
            self.init(text: Text(verbatim: String(string)), verbatimString: String(string), tone: tone, systemImage: systemImage)
        }

        private init(text: Text, verbatimString: String?, tone: Design.Tone, systemImage: String?) {
            self.text = text
            self.verbatimString = verbatimString
            self.tone = tone
            self.systemImage = systemImage
        }
    }

    private let title: Text
    private let value: String
    private let systemImage: String?
    private let tone: Design.Tone
    private let detail: Detail?
    private let isAmount: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.hidesAmounts) private var hidesAmounts
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    /// - Parameters:
    ///   - titleKey: The localised name of the number, for example "Spent today".
    ///   - value: The number, already formatted for display (for example with `MoneyFormatting`).
    ///   - systemImage: An optional decorative SF Symbol shown in a tinted tile.
    ///   - tone: The colour of the icon. The value itself always uses the primary text colour.
    ///   - detail: An optional line under the value.
    ///   - isAmount: Whether the value is an amount of money, shown as "••••" while amounts are
    ///     hidden (Today's eye button). False for a count or a percentage.
    init(
        _ titleKey: LocalizedStringKey,
        value: String,
        systemImage: String? = nil,
        tone: Design.Tone = .accent,
        detail: Detail? = nil,
        isAmount: Bool = true
    ) {
        self.init(title: Text(titleKey), value: value, systemImage: systemImage, tone: tone, detail: detail, isAmount: isAmount)
    }

    /// A tile whose title is already localised (a category or merchant name, for example).
    init(
        verbatim title: some StringProtocol,
        value: String,
        systemImage: String? = nil,
        tone: Design.Tone = .accent,
        detail: Detail? = nil,
        isAmount: Bool = true
    ) {
        self.init(title: Text(verbatim: String(title)), value: value, systemImage: systemImage, tone: tone, detail: detail,
                  isAmount: isAmount)
    }

    private init(title: Text, value: String, systemImage: String?, tone: Design.Tone, detail: Detail?, isAmount: Bool) {
        self.title = title
        self.isAmount = isAmount
        self.value = value
        self.systemImage = systemImage
        self.tone = tone
        self.detail = detail
    }

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Design.Spacing.sm))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Design.Spacing.md))
        layout {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.body.weight(.medium))
                    .foregroundStyle(tone.color)
                    .frame(width: iconSize, height: iconSize)
                    .background(tone.color.opacity(0.12), in: RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous))
            }
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                title
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
                    .lineLimit(isStacked ? nil : 2)
                Text(verbatim: shownValue)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textPrimary)
                    // Shrink a long amount a little before wrapping it.
                    .lineLimit(isStacked ? nil : 1)
                    .minimumScaleFactor(isStacked ? 1 : 0.7)
                    .animatedNumber(shownValue)
                if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.xs) {
                        if let symbol = detail.systemImage {
                            Image(systemName: symbol).imageScale(.small)
                        }
                        detailText(detail)
                    }
                    .font(.footnote)
                    .foregroundStyle(detail.tone.color)
                    .padding(.top, Design.Spacing.xxs)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .designCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValueText)
    }

    private var hidesValue: Bool { isAmount && hidesAmounts }

    /// The value, or "••••" while amounts are hidden.
    private var shownValue: String { DiscreetAmounts.amount(value, hidden: hidesValue) }

    private func detailText(_ detail: Detail) -> Text {
        if hidesAmounts, let string = detail.verbatimString {
            return Text(verbatim: DiscreetAmounts.masked(string))
        }
        return detail.text
    }

    private var accessibilityValueText: Text {
        let spokenValue = Text(verbatim: DiscreetAmounts.spokenAmount(value, hidden: hidesValue))
        guard let detail else { return spokenValue }
        if hidesAmounts, let string = detail.verbatimString {
            return spokenValue + Text(verbatim: ", ") + Text(verbatim: DiscreetAmounts.spoken(DiscreetAmounts.masked(string)))
        }
        return spokenValue + Text(verbatim: ", ") + detail.text
    }
}

#if DEBUG
private struct StatTilePreview: View {
    var body: some View {
        ScrollView {
            VStack(spacing: Design.Spacing.md) {
                StatTile(
                    verbatim: "Spent today", value: "£42.10", systemImage: "sterlingsign.circle",
                    detail: .init(verbatim: "£8.00 more than usual", tone: .warning, systemImage: "arrow.up.right"))
                HStack(alignment: .top, spacing: Design.Spacing.md) {
                    StatTile(
                        verbatim: "Left this month", value: "£215.50", systemImage: "checkmark.circle", tone: .positive,
                        detail: .init(verbatim: "On track", tone: .positive))
                    StatTile(
                        verbatim: "Over budget", value: "£1,234,567.89", systemImage: "exclamationmark.triangle", tone: .negative)
                }
                StatTile(verbatim: "Places visited", value: "7", isAmount: false)
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
    }
}

#Preview("Stat tile, light") {
    StatTilePreview()
}

#Preview("Stat tile, dark") {
    StatTilePreview().preferredColorScheme(.dark)
}

#Preview("Stat tile, amounts hidden") {
    StatTilePreview().environment(\.hidesAmounts, true)
}

#Preview("Stat tile, largest text") {
    StatTilePreview().dynamicTypeSize(.accessibility5)
}
#endif
