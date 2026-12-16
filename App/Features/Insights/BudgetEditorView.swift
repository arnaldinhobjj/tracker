import SharedModels
import SwiftUI

/// Monthly limits per category, the user's own categories included (`budgetableCategories`).
/// An empty field means no budget for that category.
struct BudgetEditorView: View {
    let model: InsightsViewModel
    /// DayLedger AI, to suggest budgets (only offered when it's available).
    var assistant: SpendingAssistant?
    /// Amounts to fill in when the editor opens (the Budgets card's "Set budgets from my
    /// average"); nothing is saved until Save.
    var prefill: [SpendCategory: Int] = [:]

    @Environment(\.dismiss) private var dismiss
    @State private var texts: [SpendCategory: String] = [:]
    @State private var hasLoaded = false
    /// Why DayLedger AI suggested each budget (shown until the editor closes).
    @State private var reasons: [SpendCategory: String] = [:]
    @FocusState private var focused: SpendCategory?
    /// Each category's recent average, worked out when the editor opens.
    @State private var averages: [SpendCategory: Int] = [:]
    @State private var filledFromAverage = false
    /// The budgets with "Roll over" on (saved with the amounts).
    @State private var rollover: Set<SpendCategory> = []

    var body: some View {
        NavigationStack {
            Form {
                if let assistant, assistant.isAvailable {
                    Section {
                        Button {
                            Task { await suggest(using: assistant) }
                        } label: {
                            HStack {
                                Label("Suggest budgets from my spending", systemImage: "sparkles")
                                if assistant.isSuggestingBudgets {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(!assistant.canSuggestBudgets)
                        .accessibilityIdentifier("suggestBudgets")
                    } footer: {
                        if !reasons.isEmpty {
                            Text("Suggestions are filled in below. Change any of them, then Save.")
                        } else if assistant.summary().finishedMonths.isEmpty {
                            Text("DayLedger AI needs a full month of spending to suggest budgets.")
                        }
                    }
                }
                if !averages.isEmpty {
                    Section {
                        Button {
                            fillFromAverages()
                        } label: {
                            Label("Fill in from my average spending", systemImage: "equal.circle")
                        }
                        .accessibilityIdentifier("fillBudgetsFromAverage")
                    } footer: {
                        if filledFromAverage {
                            Text("Each category's average over the last \(InsightsViewModel.averageBudgetMonths) full months, rounded up to £5. Change any of them, then Save.")
                        } else {
                            Text("Uses each category's average over the last \(InsightsViewModel.averageBudgetMonths) full months. Worked out on this iPhone.")
                        }
                    }
                }
                Section {
                    ForEach(BudgetCalculator.budgetableCategories, id: \.self) { category in
                        row(for: category)
                        if hasBudget(category) {
                            rolloverToggle(for: category)
                        }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        let total = Self.totalMinor(texts)
                        if total > 0 {
                            if let usual = model.trendAverageMinor, usual > 0 {
                                Text("These add up to \(MoneyFormatting.string(minorUnits: total)) a month. You usually spend about \(MoneyFormatting.string(minorUnits: usual)) a month in all.")
                                    .accessibilityIdentifier("budgetsTotal")
                            } else {
                                Text("These add up to \(MoneyFormatting.string(minorUnits: total)) a month.")
                                    .accessibilityIdentifier("budgetsTotal")
                            }
                        }
                        Text("Budgets reset at the start of each month and are kept on this iPhone.")
                        Text("With Roll over on, what's left at the end of a month is added to the next month's budget, and an overspend comes off it.")
                    }
                }
            }
            .alert(item: Binding(get: { assistant?.error }, set: { assistant?.error = $0 })) { error in
                Alert(title: Text(error.title), message: Text(error.message))
            }
            .navigationTitle("Monthly budgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(hasInvalidAmount)
                        .accessibilityIdentifier("saveBudgets")
                }
            }
            .onAppear {
                guard !hasLoaded else { return }
                hasLoaded = true
                // A budget for one of the user's categories that has since been deleted is left out.
                let budgetable = Set(BudgetCalculator.budgetableCategories)
                for (category, amount) in model.settings.categoryBudgets where budgetable.contains(category) {
                    texts[category] = Self.text(for: amount)
                }
                averages = model.averageBudgets()
                rollover = BudgetRollover.enabledCategories
                if !prefill.isEmpty {
                    for (category, amount) in prefill where budgetable.contains(category) {
                        texts[category] = Self.text(for: amount)
                    }
                    filledFromAverage = true
                }
            }
        }
    }

    private func row(for category: SpendCategory) -> some View {
        let binding = Binding(get: { texts[category] ?? "" }, set: { texts[category] = $0 })
        let isInvalid = isInvalid(texts[category])
        return LabeledContent {
            TextField("No budget", text: binding)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused, equals: category)
                .accessibilityLabel(Text("\(category.displayName) monthly budget, in pounds"))
                .accessibilityIdentifier("budget.\(category.rawValue)")
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.displayName)
                    if let reason = reasons[category], !reason.isEmpty {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if isInvalid {
                        Text("Enter an amount in pounds, like 150 or 12.50")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            } icon: {
                Image(systemName: category.symbolName)
                    .foregroundStyle(category.tint(or: Design.Palette.accent))
            }
        }
    }

    private func hasBudget(_ category: SpendCategory) -> Bool {
        texts[category].flatMap(BudgetCalculator.minorUnits(fromTyped:)) != nil
    }

    private func rolloverToggle(for category: SpendCategory) -> some View {
        Toggle(isOn: Binding(get: { rollover.contains(category) },
                             set: { if $0 { rollover.insert(category) } else { rollover.remove(category) } })) {
            Label("Roll over", systemImage: "arrow.uturn.forward")
        }
        .accessibilityLabel(Text("Roll over \(category.displayName) budget"))
        .accessibilityIdentifier("rollover.\(category.rawValue)")
    }

    /// Fills in the suggested budgets (other categories are left as they are). Nothing is saved
    /// until Save.
    private func suggest(using assistant: SpendingAssistant) async {
        let suggestions = await assistant.suggestBudgets()
        for suggestion in suggestions {
            texts[suggestion.category] = Self.text(for: suggestion.amountMinor)
            reasons[suggestion.category] = suggestion.reason
        }
    }

    /// Fills in each category that has an average (others are left as they are). Nothing is
    /// saved until Save.
    private func fillFromAverages() {
        for (category, amount) in averages {
            texts[category] = Self.text(for: amount)
            reasons[category] = nil
        }
        filledFromAverage = true
    }

    private func isInvalid(_ text: String?) -> Bool {
        guard let text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return BudgetCalculator.minorUnits(fromTyped: text) == nil
    }

    private var hasInvalidAmount: Bool {
        texts.values.contains { isInvalid($0) }
    }

    private func save() {
        var budgets: [SpendCategory: Int] = [:]
        for (category, text) in texts {
            if let amount = BudgetCalculator.minorUnits(fromTyped: text) {
                budgets[category] = amount
            }
        }
        // Before the budgets, whose saving reloads Insights.
        for category in BudgetCalculator.budgetableCategories {
            BudgetRollover.setEnabled(rollover.contains(category) && budgets[category] != nil, for: category)
        }
        model.setBudgets(budgets)
        dismiss()
    }

    /// What the typed budgets add up to (blank and invalid fields count as nothing).
    static func totalMinor(_ texts: [SpendCategory: String]) -> Int {
        texts.values.compactMap { BudgetCalculator.minorUnits(fromTyped: $0) }.filter { $0 > 0 }.reduce(0, +)
    }

    /// 15000 -> "150", 1250 -> "12.50".
    static func text(for minorUnits: Int) -> String {
        minorUnits % 100 == 0 ? String(minorUnits / 100) : String(format: "%d.%02d", minorUnits / 100, minorUnits % 100)
    }
}
