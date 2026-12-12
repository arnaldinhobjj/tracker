import SharedModels
import SwiftUI

/// The sheet for putting more money aside for a goal: type an amount, or pick one of the
/// shortcuts.
struct AddMoneyView: View {
    let model: GoalsModel
    let goal: SavingsGoal

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isFocused: Bool

    /// The round amounts offered as shortcuts.
    static let shortcutsMinor = [1_000, 2_500, 5_000, 10_000]

    private var amountMinor: Int? {
        GoalAmount.minorUnits(fromTyped: text)
    }

    private var isInvalid: Bool {
        !text.trimmingCharacters(in: .whitespaces).isEmpty && amountMinor == nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        TextField("Amount", text: $text)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($isFocused)
                            .accessibilityLabel(Text("Amount to add, in pounds"))
                            .accessibilityIdentifier("addMoneyAmount")
                    } label: {
                        VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                            Text("Add")
                            if isInvalid {
                                Text("Enter an amount in pounds, like 150 or 12.50")
                                    .font(.caption)
                                    .foregroundStyle(Design.Palette.warning)
                            }
                        }
                    }
                } footer: {
                    Text(verbatim: footer)
                        .accessibilityIdentifier("addMoneyResult")
                }

                Section {
                    ForEach(Self.shortcutsMinor, id: \.self) { amount in
                        Button {
                            text = GoalAmount.typedText(forMinorUnits: amount)
                        } label: {
                            Text(verbatim: MoneyFormatting.string(minorUnits: amount))
                        }
                        .accessibilityIdentifier("addMoney.\(amount)")
                    }
                    if goal.remainingMinor > 0 {
                        Button {
                            text = GoalAmount.typedText(forMinorUnits: goal.remainingMinor)
                        } label: {
                            Text("All that's left: \(MoneyFormatting.string(minorUnits: goal.remainingMinor))")
                        }
                        .accessibilityIdentifier("addMoney.remaining")
                    }
                } header: {
                    Text("Quick amounts")
                }
            }
            .navigationTitle(Text(verbatim: goal.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let amountMinor else { return }
                        if model.addMoney(amountMinor, to: goal.id) { dismiss() }
                    }
                    .disabled(amountMinor == nil)
                    .accessibilityIdentifier("confirmAddMoney")
                }
            }
            .alert(item: Binding(get: { model.error }, set: { model.error = $0 })) { error in
                Alert(title: Text(error.title), message: Text(error.message))
            }
            .onAppear { isFocused = true }
        }
    }

    /// What the goal stands at now, or will with the typed amount.
    private var footer: String {
        guard let amountMinor else {
            return String(localized: "Saved so far: \(GoalText.progress(goal)).")
        }
        let after = goal.adding(amountMinor)
        return after.isReached
            ? String(localized: "That takes it to \(MoneyFormatting.string(minorUnits: after.savedMinor)): goal reached.")
            : String(localized: "That takes it to \(GoalText.progress(after)).")
    }
}
