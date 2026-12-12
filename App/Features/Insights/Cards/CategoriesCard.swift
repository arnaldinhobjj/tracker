import SharedModels
import SwiftUI

/// The Categories card: the three biggest categories and what the rest came to. Every category,
/// the top merchants and what's up or new are on its "See all" page.
struct CategoriesCard: View {
    let model: InsightsViewModel
    let seeAll: () -> Void

    private var text: InsightsText { InsightsText(model: model) }

    var body: some View {
        let summary = InsightsCards.categories(model.byCategory)
        InsightsCardContainer(card: .categories, title: String(localized: "Categories"), seeAll: seeAll) {
            if summary.shown.isEmpty {
                Text(model.isCurrentMonth ? LocalizedStringKey("No spending yet this month.") : LocalizedStringKey("No spending this month."))
                    .foregroundStyle(Design.Palette.textSecondary)
            } else {
                ForEach(summary.shown) { spend in
                    CategorySpendRow(spend: spend, totalMinor: summary.totalMinor, changeText: text.categoryChangeText(spend))
                        .accessibilityIdentifier("topCategory")
                }
                if summary.otherCount > 0 {
                    CardMoreLine(text: summary.otherCount == 1
                        ? String(localized: "1 more category, \(MoneyFormatting.string(minorUnits: summary.otherMinor))")
                        : String(localized: "\(summary.otherCount) more categories, \(MoneyFormatting.string(minorUnits: summary.otherMinor))"))
                        .accessibilityIdentifier("otherCategories")
                }
            }
        }
    }
}
