import SharedModels
import SwiftUI

/// Monthly limits per category. An empty field means no budget for that category.
struct BudgetEditorView: View {
    let model: InsightsViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var texts: [SpendCategory: String] = [:]
    @State private var hasLoaded = false
    @FocusState private var focused: SpendCategory?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(BudgetCalculator.budgetableCategories, id: \.self) { category in
                        row(for: category)
                    }
                } footer: {
                    Text("Budgets reset at the start of each month and are kept on this iPhone.")
                }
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
                for (category, amount) in model.settings.categoryBudgets {
                    texts[category] = Self.text(for: amount)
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
                    if isInvalid {
                        Text("Enter an amount in pounds, like 150 or 12.50")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            } icon: {
                Image(systemName: category.symbolName)
            }
        }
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
        model.setBudgets(budgets)
        dismiss()
    }

    /// 15000 -> "150", 1250 -> "12.50".
    static func text(for minorUnits: Int) -> String {
        minorUnits % 100 == 0 ? String(minorUnits / 100) : String(format: "%d.%02d", minorUnits / 100, minorUnits % 100)
    }
}
