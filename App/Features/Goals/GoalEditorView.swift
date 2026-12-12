import SharedModels
import SwiftUI

/// The form for a new goal or an existing one: its name, what it costs, what is already put
/// aside and, optionally, the day it should be reached by.
struct GoalEditorView: View {
    let model: GoalsModel
    /// The goal being edited, as it was when the form opened. Nil: a new goal.
    let original: SavingsGoal?
    private var goalID: String? { original?.id }

    @Environment(\.dismiss) private var dismiss
    @State private var draft: GoalDraft
    /// The earliest day the date picker offers: today, or the goal's own date if that has passed.
    private let earliestDate: Date
    @FocusState private var focused: Field?

    private enum Field {
        case name, target, saved
    }

    init(model: GoalsModel, goal: SavingsGoal? = nil) {
        self.model = model
        original = goal
        let suggested = GoalDraft.suggestedDate()
        _draft = State(initialValue: goal.map { GoalDraft(goal: $0, suggestedDate: suggested) } ?? GoalDraft(suggestedDate: suggested))
        let today = Calendar.current.startOfDay(for: Date())
        earliestDate = min(today, goal?.targetDate ?? today)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, like Holiday", text: $draft.name)
                        .focused($focused, equals: .name)
                        .submitLabel(.next)
                        .onSubmit { focused = .target }
                        .accessibilityLabel(Text("Goal name"))
                        .accessibilityIdentifier("goalName")
                    amountRow(String(localized: "Target"), prompt: String(localized: "Amount"), text: $draft.targetText, field: .target,
                              warning: draft.showsWarning(for: .targetInvalid),
                              label: String(localized: "Target amount, in pounds"), identifier: "goalTarget")
                    amountRow(String(localized: "Saved so far"), prompt: String(localized: "Nothing yet"), text: $draft.savedText, field: .saved,
                              warning: draft.showsWarning(for: .savedInvalid),
                              label: String(localized: "Saved so far, in pounds"), identifier: "goalSaved")
                }

                Section {
                    Toggle("Set a target date", isOn: $draft.hasTargetDate)
                        .accessibilityIdentifier("goalHasDate")
                    if draft.hasTargetDate {
                        DatePicker("Reach it by", selection: $draft.targetDate, in: earliestDate..., displayedComponents: .date)
                            .accessibilityIdentifier("goalDate")
                    }
                } footer: {
                    Text(verbatim: footer)
                        .accessibilityIdentifier("goalMonthlyPreview")
                }
            }
            .navigationTitle(goalID == nil ? Text("New goal") : Text("Edit goal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if model.save(draft, editing: original) { dismiss() }
                    }
                    .disabled(!draft.isValid)
                    .accessibilityIdentifier("saveGoal")
                }
            }
            .alert(item: Binding(get: { model.error }, set: { model.error = $0 })) { error in
                Alert(title: Text(error.title), message: Text(error.message))
            }
            .onAppear {
                if goalID == nil { focused = .name }
            }
        }
    }

    private func amountRow(_ title: String, prompt: String, text: Binding<String>, field: Field, warning: Bool,
                           label: String, identifier: String) -> some View {
        LabeledContent {
            TextField(prompt, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focused, equals: field)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityIdentifier(identifier)
        } label: {
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: title)
                if warning {
                    Text("Enter an amount in pounds, like 150 or 12.50")
                        .font(.caption)
                        .foregroundStyle(Design.Palette.warning)
                }
            }
        }
    }

    /// What the form's goal would take a month, once enough is filled in to say.
    private var footer: String {
        guard draft.hasTargetDate else {
            return String(localized: "With a target date, DayLedger works out how much to put aside each month.")
        }
        guard let goal = draft.goal(id: goalID ?? "new") else {
            return String(localized: "Fill in the target to see how much to put aside each month.")
        }
        return GoalText.status(goal.status(), targetDate: goal.targetDate)
    }
}
