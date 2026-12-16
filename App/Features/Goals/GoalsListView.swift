import SharedModels
import SwiftUI

/// Every savings goal with its progress, soonest target date first. Opens from the Goals card in
/// Insights. A goal is added with the + button, opened by tapping it and deleted by swiping.
/// Goals marked as done are listed apart, under Completed, most recently done first.
struct GoalsListView: View {
    let environment: AppEnvironment
    @State private var model: GoalsModel
    @State private var isAddingGoal = false
    /// The goal whose page is open.
    @State private var openGoalID: String?
    /// The goal the user swiped to delete, until they confirm.
    @State private var pendingDelete: SavingsGoal?

    init(environment: AppEnvironment) {
        self.environment = environment
        _model = State(initialValue: GoalsModel(environment: environment))
    }

    var body: some View {
        List {
            if model.overview.hasNoGoals {
                ContentUnavailableView {
                    Label("No goals yet", systemImage: "target")
                } description: {
                    Text("Save towards something: a holiday, a deposit, a rainy day. DayLedger shows how far along you are and how much to put aside each month.")
                } actions: {
                    Button("Add a goal") { isAddingGoal = true }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("addFirstGoal")
                }
                .listRowBackground(Color.clear)
            } else if model.overview.isEmpty {
                // Every goal is done.
                Section {
                    ContentUnavailableView {
                        Label("Every goal reached", systemImage: "checkmark.seal")
                    } description: {
                        Text("Nice work. Add another goal to keep saving.")
                    } actions: {
                        Button("Add a goal") { isAddingGoal = true }
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("addNextGoal")
                    }
                }
                .listRowBackground(Color.clear)
                completedSection
            } else {
                Section {
                    StatTile("Saved towards your goals",
                             value: MoneyFormatting.string(minorUnits: model.overview.savedMinor),
                             systemImage: "target",
                             detail: .init(verbatim: totalsDetail))
                        .accessibilityIdentifier("goalsTotal")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    ForEach(model.overview.goals) { goal in
                        Button {
                            openGoalID = goal.id
                        } label: {
                            HStack(spacing: Design.Spacing.sm) {
                                GoalRow(goal: goal)
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Design.Palette.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("goalRow")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", role: .destructive) { pendingDelete = goal }
                        }
                    }
                } footer: {
                    Text("Goals are kept on this iPhone and, with DayLedger Pro sync on, in your account, encrypted.")
                }
                completedSection
            }
        }
        .navigationTitle("Savings goals")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isAddingGoal = true
                } label: {
                    Label("Add a goal", systemImage: "plus")
                }
                .accessibilityIdentifier("addGoal")
            }
        }
        .onAppear { model.reload() }
        // A sync can bring goals from the user's other devices.
        .onChange(of: environment.cloudSync.lastSync) { model.reload() }
        .onChange(of: WeeklyReviewLauncher.shared.savedChanges) { model.reload() } // Shortcuts' "Add money to a goal".
        .navigationDestination(item: $openGoalID) { id in
            GoalDetailView(model: model, goalID: id, roundUpsSource: RoundUpsSource(environment: environment))
        }
        .sheet(isPresented: $isAddingGoal) {
            GoalEditorView(model: model)
        }
        .confirmationDialog(
            Text("Delete \(pendingDelete?.name ?? "")?"),
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete goal", role: .destructive) {
                if let goal = pendingDelete { model.delete(id: goal.id) }
                pendingDelete = nil
            }
            .accessibilityIdentifier("confirmDeleteGoal")
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("The goal and what you've saved towards it are removed from DayLedger. Your money isn't touched.")
        }
    }

    /// The goals marked as done, with the day they were done. Tapping one opens its page.
    @ViewBuilder private var completedSection: some View {
        if !model.overview.completed.isEmpty {
            Section("Completed") {
                ForEach(model.overview.completed) { done in
                    Button {
                        openGoalID = done.id
                    } label: {
                        HStack(spacing: Design.Spacing.sm) {
                            GoalRow(goal: done.goal, completedAt: done.completedAt)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Design.Palette.textSecondary)
                                .accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("completedGoalRow")
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) { pendingDelete = done.goal }
                    }
                }
            }
        }
    }

    /// "of £1,700.00. £125.00 a month gets you there in time."
    private var totalsDetail: String {
        let overview = model.overview
        let target = MoneyFormatting.string(minorUnits: overview.targetMinor)
        guard overview.monthlyNeededMinor > 0 else { return String(localized: "of \(target)") }
        return String(localized: "of \(target). \(MoneyFormatting.string(minorUnits: overview.monthlyNeededMinor)) a month gets you there in time.")
    }
}
