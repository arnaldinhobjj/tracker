import SharedModels
import SwiftUI

/// The This month card: the month's total and how it compares. Everything else about the month
/// (payday, the charts, biggest purchases, money in and out) is on its "See all" page.
struct ThisMonthCard: View {
    let model: InsightsViewModel
    let seeAll: () -> Void

    private var text: InsightsText { InsightsText(model: model) }

    var body: some View {
        InsightsCardContainer(card: .thisMonth, title: title, seeAll: seeAll) {
            Text(MoneyFormatting.string(minorUnits: model.totalMinor))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(Design.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(model.isCurrentMonth ? Text("Spent this month") : Text("Spent"))
                .accessibilityValue(MoneyFormatting.string(minorUnits: model.totalMinor))
                .accessibilityIdentifier("monthTotal")
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                if let comparison = text.comparison {
                    Text(comparison)
                        .accessibilityIdentifier("monthComparison")
                }
                if let projected = model.projectedTotalMinor {
                    Text("On track for about \(MoneyFormatting.string(minorUnits: projected)) this month")
                        .accessibilityIdentifier("monthProjection")
                }
                if let perDay = model.averagePerDayMinor, perDay > 0 {
                    Text("About \(MoneyFormatting.string(minorUnits: perDay)) a day")
                        .accessibilityIdentifier("monthPerDay")
                }
            }
            .font(.footnote)
            .foregroundStyle(Design.Palette.textSecondary)
        }
    }

    private var title: String {
        model.isCurrentMonth ? String(localized: "Spent this month") : String(localized: "Spent")
    }
}
