import SharedModels
import SwiftUI

/// The This month card: the month's total and how it compares. Everything else about the month
/// (payday, the charts, biggest purchases, money in and out) is on its "See all" page. On the
/// current month, its foot links last month's recap (and the year in review while it is offered).
struct ThisMonthCard: View {
    let model: InsightsViewModel
    let seeAll: () -> Void
    /// Last month's recap, put in the environment by RootView. Nil in previews and elsewhere.
    @Environment(MonthlyRecapModel.self) private var recap: MonthlyRecapModel?
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    private var text: InsightsText { InsightsText(model: model) }

    var body: some View {
        InsightsCardContainer(card: .thisMonth, title: title, seeAll: seeAll) {
            Text(verbatim: DiscreetAmounts.money(minorUnits: model.totalMinor, hidden: hidesAmounts))
                .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                .foregroundStyle(Design.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel(model.isCurrentMonth ? Text("Spent this month") : Text("Spent"))
                .accessibilityValue(DiscreetAmounts.spokenAmount(MoneyFormatting.string(minorUnits: model.totalMinor),
                                                                 hidden: hidesAmounts))
                .accessibilityIdentifier("monthTotal")
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                if let comparison = text.comparison {
                    Text(comparison)
                        .accessibilityIdentifier("monthComparison")
                }
                if let projected = model.projectedTotalMinor {
                    DiscreetText(String(localized: "On track for about \(MoneyFormatting.string(minorUnits: projected)) this month"))
                        .accessibilityIdentifier("monthProjection")
                }
                if let perDay = model.averagePerDayMinor, perDay > 0 {
                    DiscreetText(String(localized: "About \(MoneyFormatting.string(minorUnits: perDay)) a day"))
                        .accessibilityIdentifier("monthPerDay")
                }
            }
            .font(.footnote)
            .foregroundStyle(Design.Palette.textSecondary)
            // The way back to last month's recap once its banner has gone. Only on the current
            // month: a past month's card isn't where "last month" means anything.
            if model.isCurrentMonth, let recap {
                MonthlyRecapEntry(model: recap)
            }
        }
    }

    private var title: String {
        model.isCurrentMonth ? String(localized: "Spent this month") : String(localized: "Spent")
    }
}
