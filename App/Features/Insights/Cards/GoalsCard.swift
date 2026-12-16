import SharedModels
import SwiftUI

/// The Goals card: how much is saved across the savings goals and the first few of them. "See all"
/// opens the goals list, where goals are added, topped up, edited and deleted.
struct GoalsCard: View {
    let environment: AppEnvironment
    /// Whether the goals list is open. The card reads the goals again when it closes.
    let isListOpen: Bool
    let open: () -> Void

    @State private var overview = GoalsOverview([])
    /// Today's eye button: amounts show as "••••".
    @Environment(\.hidesAmounts) private var hidesAmounts

    var body: some View {
        let title = String(localized: "Savings goals")
        DesignCard {
            SectionHeader(verbatim: title, subtitle: subtitle) {
                // Borderless, so a tap elsewhere on the row doesn't press it.
                Button("See all", action: open)
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("See all: \(title)"))
                    .accessibilityHint(Text("Opens your goals, where you can add money to them."))
                    .accessibilityIdentifier("seeAll.goals")
            }
            if overview.isEmpty {
                Text("Save towards something, like a holiday or a rainy day, and see how much to put aside each month.")
                    .foregroundStyle(Design.Palette.textSecondary)
                Button("Set a goal", action: open)
                    .buttonStyle(.borderless)
                    .accessibilityHint(Text("Opens your goals, where you can add one."))
                    .frame(minHeight: Design.Size.minimumTapTarget)
                    .accessibilityIdentifier("setGoal")
            } else {
                let preview = overview.preview()
                ForEach(preview.shown) { goal in
                    GoalRow(goal: goal)
                }
                if preview.hiddenCount > 0 {
                    CardMoreLine(text: preview.hiddenCount == 1 ? String(localized: "1 more goal")
                                                                : String(localized: "\(preview.hiddenCount) more goals"))
                        .accessibilityIdentifier("otherGoals")
                }
            }
        }
        // VoiceOver can move between cards as containers, each named after its heading.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .onAppear { reload() }
        .onChange(of: isListOpen) { reload() }
        // A sync can bring goals from the user's other devices.
        .onChange(of: environment.cloudSync.lastSync) { reload() }
        .onChange(of: WeeklyReviewLauncher.shared.savedChanges) { reload() } // Shortcuts' "Add money to a goal".
    }

    /// "£330.00 of £1,700.00 saved".
    private var subtitle: String? {
        guard !overview.isEmpty else { return nil }
        let line = String(localized: "\(MoneyFormatting.string(minorUnits: overview.savedMinor)) of \(MoneyFormatting.string(minorUnits: overview.targetMinor)) saved")
        return hidesAmounts ? DiscreetAmounts.masked(line) : line
    }

    private func reload() {
        // Goals marked as done are left off the card (they're under Completed in the list).
        let latest = GoalsOverview(environment.cloudSync.goals.goals(), completed: CompletedGoals(defaults: environment.defaults))
        if latest != overview { overview = latest }
    }
}
