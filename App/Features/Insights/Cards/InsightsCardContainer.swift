import SharedModels
import SwiftUI

/// One Insights card: a heading with a "See all" button, then the group's key figures.
///
/// The card is a row of the Insights list. It draws its own surface with the design kit, so the
/// list's row background, insets and separator are switched off.
struct InsightsCardContainer<Content: View>: View {
    let card: InsightsCard
    let title: String
    let subtitle: String?
    let seeAll: () -> Void
    let content: Content
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    init(card: InsightsCard, title: String, subtitle: String? = nil, seeAll: @escaping () -> Void,
         @ViewBuilder content: () -> Content) {
        self.card = card
        self.title = title
        self.subtitle = subtitle
        self.seeAll = seeAll
        self.content = content()
    }

    var body: some View {
        DesignCard {
            SectionHeader(verbatim: title, subtitle: subtitle.map { hidesAmounts ? DiscreetAmounts.masked($0) : $0 }) {
                // Borderless, so a tap elsewhere on the row doesn't press it.
                Button("See all", action: seeAll)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("See all: \(title)"))
                    .accessibilityIdentifier("seeAll.\(card.rawValue)")
            }
            content
        }
        // VoiceOver can move between cards as containers, each named after its heading.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// A named figure on a card: "Weekend day … £20.00". Read by VoiceOver as one item.
struct CardFigureRow: View {
    let title: String
    let value: String
    var detail: String?
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        // At the accessibility text sizes the amount goes under the name, so neither is squeezed
        // into a narrow column.
        AdaptiveFigureStack {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: title)
                    .foregroundStyle(Design.Palette.textPrimary)
                if let detail {
                    DiscreetText(detail)
                        .font(.footnote)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
            }
        } trailing: {
            DiscreetText(value)
                .monospacedDigit()
                .foregroundStyle(Design.Palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Read as one item: the name, then the amount, then the detail.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: DiscreetAmounts.spokenLine(detail.map { "\(value), \($0)" } ?? value, hidden: hidesAmounts)))
    }
}

/// The line under a card's rows saying what the "See all" page adds: "4 more categories, £120.00".
struct CardMoreLine: View {
    let text: String

    var body: some View {
        DiscreetText(text)
            .font(.footnote)
            .foregroundStyle(Design.Palette.textSecondary)
    }
}
