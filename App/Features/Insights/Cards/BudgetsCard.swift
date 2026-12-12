import SharedModels
import SwiftUI

/// The Budgets card: the budgets that most need a look (over first, then close to the limit) and
/// the button to set them. Every budget and every line about them is on its "See all" page.
struct BudgetsCard: View {
    let model: InsightsViewModel
    let seeAll: () -> Void
    let edit: () -> Void

    init(model: InsightsViewModel, seeAll: @escaping () -> Void, edit: @escaping () -> Void) {
        self.model = model
        self.seeAll = seeAll
        self.edit = edit
        // This card is always part of Insights, so this is where the tab's figures are handed to
        // the page a budget alert or renewal reminder opens. That page then shows, and changes,
        // the same budgets and regular payments as the cards here.
        ItemLinkCenter.shared.register(insights: model)
    }

    var body: some View {
        let summary = InsightsCards.budgets(model.budgets)
        InsightsCardContainer(card: .budgets, title: String(localized: "Budgets"), subtitle: subtitle(summary), seeAll: seeAll) {
            if summary.shown.isEmpty {
                Text("Set a monthly limit for a category to see how you're doing against it.")
                    .foregroundStyle(Design.Palette.textSecondary)
            } else {
                ForEach(summary.shown) { status in
                    BudgetRow(status: status, dailyAllowanceMinor: model.dailyAllowanceMinor(for: status),
                              paceDifferenceMinor: model.paceDifferenceMinor(for: status))
                }
                if summary.hiddenCount > 0 {
                    CardMoreLine(text: summary.hiddenCount == 1 ? String(localized: "1 more budget")
                                                                : String(localized: "\(summary.hiddenCount) more budgets"))
                        .accessibilityIdentifier("otherBudgets")
                }
            }
            Button(model.budgets.isEmpty ? LocalizedStringKey("Set budgets") : LocalizedStringKey("Edit budgets"), action: edit)
                .buttonStyle(.borderless)
                .frame(minHeight: Design.Size.minimumTapTarget)
                .accessibilityIdentifier("editBudgets")
        }
    }

    /// "1 over, 2 close to the limit", or "All 3 under their limit".
    private func subtitle(_ summary: BudgetCardSummary) -> String? {
        let count = model.budgets.count
        guard count > 0 else { return nil }
        var parts: [String] = []
        if summary.overCount > 0 { parts.append(String(localized: "\(summary.overCount) over")) }
        if summary.nearLimitCount > 0 { parts.append(String(localized: "\(summary.nearLimitCount) close to the limit")) }
        guard !parts.isEmpty else {
            return count == 1 ? String(localized: "Under its limit") : String(localized: "All \(count) under their limit")
        }
        return parts.joined(separator: ", ")
    }
}
