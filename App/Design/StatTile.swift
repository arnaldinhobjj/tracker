import SwiftUI

/// A small card showing one number with its name: "Spent today, £42.10".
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

        /// - Parameters:
        ///   - key: The localised line, for example "£8 more than usual".
        ///   - systemImage: An optional decorative SF Symbol, such as "arrow.up.right".
        init(_ key: LocalizedStringKey, tone: Design.Tone = .neutral, systemImage: String? = nil) {
            self.init(text: Text(key), tone: tone, systemImage: systemImage)
        }

        /// A line that is already localised or formatted.
        init(verbatim string: some StringProtocol, tone: Design.Tone = .neutral, systemImage: String? = nil) {
            self.init(text: Text(verbatim: String(string)), tone: tone, systemImage: systemImage)
        }

        private init(text: Text, tone: Design.Tone, systemImage: String?) {
            self.text = text
            self.tone = tone
            self.systemImage = systemImage
        }
    }

    private let title: Text
    private let value: String
    private let systemImage: String?
    private let tone: Design.Tone
    private let detail: Detail?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    /// - Parameters:
    ///   - titleKey: The localised name of the number, for example "Spent today".
    ///   - value: The number, already formatted for display (for example with `MoneyFormatting`).
    ///   - systemImage: An optional decorative SF Symbol shown in a tinted tile.
    ///   - tone: The colour of the icon. The value itself always uses the primary text colour.
    ///   - detail: An optional line under the value.
    init(
        _ titleKey: LocalizedStringKey,
        value: String,
        systemImage: String? = nil,
        tone: Design.Tone = .accent,
        detail: Detail? = nil
    ) {
        self.init(title: Text(titleKey), value: value, systemImage: systemImage, tone: tone, detail: detail)
    }

    /// A tile whose title is already localised (a category or merchant name, for example).
    init(
        verbatim title: some StringProtocol,
        value: String,
        systemImage: String? = nil,
        tone: Design.Tone = .accent,
        detail: Detail? = nil
    ) {
        self.init(title: Text(verbatim: String(title)), value: value, systemImage: systemImage, tone: tone, detail: detail)
    }

    private init(title: Text, value: String, systemImage: String?, tone: Design.Tone, detail: Detail?) {
        self.title = title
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
                Text(verbatim: value)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textPrimary)
                    // Shrink a long amount a little before wrapping it.
                    .lineLimit(isStacked ? nil : 1)
                    .minimumScaleFactor(isStacked ? 1 : 0.7)
                    .animatedNumber(value)
                if let detail {
                    HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.xs) {
                        if let symbol = detail.systemImage {
                            Image(systemName: symbol).imageScale(.small)
                        }
                        detail.text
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

    private var accessibilityValueText: Text {
        if let detail {
            Text(verbatim: value) + Text(verbatim: ", ") + detail.text
        } else {
            Text(verbatim: value)
        }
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
                StatTile(verbatim: "Places visited", value: "7")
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

#Preview("Stat tile, largest text") {
    StatTilePreview().dynamicTypeSize(.accessibility5)
}
#endif
