import SharedModels
import SwiftUI

/// One goal's page: how far along it is, what it still takes and how much to put aside each
/// month, with buttons to add money, edit it and delete it. The ring fills up as the page opens and
/// the figures roll to their new values when money is added (neither with Reduce Motion).
struct GoalDetailView: View {
    let model: GoalsModel
    let goalID: String

    @Environment(\.dismiss) private var dismiss
    @State private var isAddingMoney = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false

    var body: some View {
        Group {
            if let goal = model.goal(id: goalID) {
                page(for: goal)
            } else {
                // Deleted here, or on another device while this page was open.
                ContentUnavailableView("This goal was deleted", systemImage: "target")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .alert(item: Binding(get: { isAddingMoney || isEditing ? nil : model.error }, set: { model.error = $0 })) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    private func page(for goal: SavingsGoal) -> some View {
        let status = goal.status()
        return List {
            Section {
                VStack(spacing: Design.Spacing.md) {
                    ProgressRing(verbatim: goal.name, progress: goal.fraction, tone: GoalText.tone(status),
                                 diameter: 132, lineWidth: 14,
                                 valueDescription: Text(verbatim: GoalText.progress(goal))) {
                        Text(verbatim: ProgressRingMath.percentText(goal.fraction))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                            .animatedNumber(goal.fraction)
                    }
                    .progressRingFillsOnAppear()
                    .accessibilityIdentifier("goalProgress")
                    Text(verbatim: GoalText.status(status, targetDate: goal.targetDate))
                        .font(.subheadline)
                        .foregroundStyle(Design.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .animatedNumber(status)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("goalStatus")
                    Button {
                        isAddingMoney = true
                    } label: {
                        Label("Add money", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget - Design.Spacing.lg)
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("addMoney")
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            Section {
                figure("Saved", MoneyFormatting.string(minorUnits: max(0, goal.savedMinor)), identifier: "goalDetailSaved")
                figure("Target", MoneyFormatting.string(minorUnits: goal.targetMinor), identifier: "goalDetailTarget")
                figure("Left to save", MoneyFormatting.string(minorUnits: goal.remainingMinor), identifier: "goalDetailRemaining")
                if let targetDate = goal.targetDate {
                    figure("Reach it by", GoalText.date(targetDate), identifier: "goalDetailDate")
                }
                if case .monthly(let amount, let months) = status {
                    figure(months == 1 ? "Needed this month" : "Needed each month",
                           MoneyFormatting.string(minorUnits: amount), identifier: "goalDetailMonthly")
                }
            } footer: {
                if case .monthly(_, let months) = status, months > 1 {
                    Text("Over the \(months) months left, counting this one. It's rounded up to the penny, so saving it every month gets you there.")
                } else if goal.targetDate == nil, !goal.isReached {
                    Text("Edit the goal to set a target date and see how much to put aside each month.")
                }
            }

            Section {
                Button("Delete goal", role: .destructive) { isConfirmingDelete = true }
                    .accessibilityIdentifier("deleteGoal")
            }
        }
        .navigationTitle(Text(verbatim: goal.name))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { isEditing = true }
                    .accessibilityIdentifier("editGoal")
            }
        }
        .sheet(isPresented: $isAddingMoney) {
            AddMoneyView(model: model, goal: goal)
        }
        .sheet(isPresented: $isEditing) {
            GoalEditorView(model: model, goal: goal)
        }
        .confirmationDialog(Text("Delete \(goal.name)?"), isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete goal", role: .destructive) {
                if model.delete(id: goal.id) { dismiss() }
            }
            .accessibilityIdentifier("confirmDeleteGoal")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The goal and what you've saved towards it are removed from DayLedger. Your money isn't touched.")
        }
    }

    private func figure(_ title: LocalizedStringKey, _ value: String, identifier: String) -> some View {
        LabeledContent {
            Text(verbatim: value)
                .monospacedDigit()
                .animatedNumber(value)
        } label: {
            Text(title)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}
