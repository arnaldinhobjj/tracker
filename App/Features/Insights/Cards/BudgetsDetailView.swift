import SharedModels
import SwiftUI

/// "See all" for the Budgets card: every budget and everything Insights says about them.
struct BudgetsDetailView: View {
    let model: InsightsViewModel
    let assistant: SpendingAssistant
    @State private var isEditingBudgets = false
    /// The budget an alert was about, while it is highlighted.
    @State private var focused: ItemLink?

    var body: some View {
        List {
            Section {
                if model.budgets.isEmpty {
                    Text("Set a monthly limit for a category to see how you're doing against it.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(model.budgets) { status in
                        VStack(alignment: .leading, spacing: 4) {
                            BudgetRow(status: status, dailyAllowanceMinor: model.dailyAllowanceMinor(for: status),
                                      paceDifferenceMinor: model.paceDifferenceMinor(for: status))
                            if let rolledOver = Self.rolloverText(status) {
                                Text(rolledOver)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .accessibilityIdentifier("budgetRollover")
                            }
                        }
                        .id(ItemLink.budget(status.category))
                        .itemHighlight(focused == .budget(status.category))
                    }
                }
                Button(model.budgets.isEmpty ? LocalizedStringKey("Set budgets") : LocalizedStringKey("Edit budgets")) { isEditingBudgets = true }
                    .accessibilityIdentifier("editBudgetsAll")
            } header: {
                Text("Budgets")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let projected = model.projectedAgainstBudgetsMinor, abs(projected) >= 100 {
                        Text(projected > 0
                             ? String(localized: "At this pace, budgeted categories end the month about \(MoneyFormatting.string(minorUnits: projected)) over their budgets.")
                             : String(localized: "At this pace, budgeted categories end the month about \(MoneyFormatting.string(minorUnits: -projected)) under their budgets."))
                            .accessibilityIdentifier("budgetsProjection")
                    }
                    if !model.overAgain.isEmpty {
                        Text("Over budget last month too: \(model.overAgain.map(\.displayName).formatted(.list(type: .and))).")
                            .accessibilityIdentifier("overAgain")
                    }
                    let unused = model.unusedBudgets
                    if !unused.isEmpty {
                        Text("Nothing spent yet: \(unused.map(\.category.displayName).formatted(.list(type: .and))).")
                            .accessibilityIdentifier("unusedBudgets")
                    }
                    if model.isCurrentMonth, let closest = model.closestToLimit, closest.level == .nearLimit {
                        Text("Closest to its limit: \(closest.category.displayName) (\(closest.fraction.formatted(.percent.precision(.fractionLength(0)))) used).")
                            .accessibilityIdentifier("closestToLimit")
                    }
                    if model.isCurrentMonth, let most = model.mostLeft {
                        Text("Most left: \(most.category.displayName) (\(MoneyFormatting.string(minorUnits: most.remainingMinor))).")
                            .accessibilityIdentifier("mostLeft")
                    }
                    if let share = model.budgetedSharePercent, share < 100 {
                        Text("Your budgets cover \((Double(share) / 100).formatted(.percent.precision(.fractionLength(0)))) of this month's spending.")
                            .accessibilityIdentifier("budgetedShare")
                    }
                    if let most = model.mostOver {
                        Text("Most over: \(most.category.displayName) (\(MoneyFormatting.string(minorUnits: -most.remainingMinor)) over).")
                            .accessibilityIdentifier("mostOver")
                    }
                    if model.totalOverMinor > 0 {
                        Text("\(MoneyFormatting.string(minorUnits: model.totalOverMinor)) over across the budgets you've gone over.")
                            .accessibilityIdentifier("budgetsTotalOver")
                    }
                    if model.budgets.count > 1 {
                        Text("\(model.budgetsUnder) of \(model.budgets.count) budgets still under their limit.")
                            .accessibilityIdentifier("budgetsUnder")
                    }
                    if !model.budgets.isEmpty && model.unbudgetedMinor > 0 {
                        Text("\(MoneyFormatting.string(minorUnits: model.unbudgetedMinor)) went to categories without a budget.")
                            .accessibilityIdentifier("unbudgetedSpend")
                        if let largest = model.largestUnbudgeted {
                            Text("The most in \(largest.category.displayName) (\(MoneyFormatting.string(minorUnits: largest.amountMinor))).")
                                .accessibilityIdentifier("largestUnbudgeted")
                        }
                    }
                }
            }
        }
        .navigationTitle("Budgets")
        .navigationBarTitleDisplayMode(.inline)
        // A budget alert leads here: read which budget it was about, scroll to it and highlight it.
        .itemFocus($focused) { if case .budget = $0 { true } else { false } }
        .sheet(isPresented: $isEditingBudgets, onDismiss: { model.reload() }) {
            BudgetEditorView(model: model, assistant: assistant)
        }
    }

    /// "Includes £20.00 rolled over from last month", or what last month's overspend took off.
    static func rolloverText(_ status: BudgetStatus) -> String? {
        if status.rolledOverMinor > 0 {
            return String(localized: "Includes \(MoneyFormatting.string(minorUnits: status.rolledOverMinor)) rolled over from last month.")
        }
        if status.rolledOverMinor < 0 {
            return String(localized: "\(MoneyFormatting.string(minorUnits: -status.rolledOverMinor)) less after last month's overspend.")
        }
        return nil
    }
}
