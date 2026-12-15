import SharedModels
import SwiftUI

/// The wording for a goal's figures, shared by the Goals card, the list and the goal's page.
enum GoalText {
    /// "£300.00 of £1,200.00".
    static func progress(_ goal: SavingsGoal) -> String {
        String(localized: "\(MoneyFormatting.string(minorUnits: max(0, goal.savedMinor))) of \(MoneyFormatting.string(minorUnits: goal.targetMinor))")
    }

    /// The line under a goal's name: what it still takes, and by when.
    static func status(_ status: GoalStatus, targetDate: Date?) -> String {
        switch status {
        case .reached:
            return String(localized: "Goal reached")
        case .overdue(let remaining):
            return String(localized: "\(MoneyFormatting.string(minorUnits: remaining)) to go. The target date has passed.")
        case .monthly(let amount, let months):
            let money = MoneyFormatting.string(minorUnits: amount)
            guard let targetDate else { return String(localized: "\(money) a month") }
            let day = date(targetDate)
            return months == 1 ? String(localized: "\(money) to go by \(day)")
                               : String(localized: "\(money) a month to reach it by \(day)")
        case .open(let remaining):
            return String(localized: "\(MoneyFormatting.string(minorUnits: remaining)) to go")
        }
    }

    /// "Done on 15 December 2026": a goal marked as done.
    static func completed(_ date: Date) -> String {
        String(localized: "Done on \(GoalText.date(date))")
    }

    /// "12 June 2027".
    static func date(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide).year())
    }

    /// The colour that goes with a status. The status line always says the same in words.
    static func tone(_ status: GoalStatus) -> Design.Tone {
        switch status {
        case .reached: .positive
        case .overdue: .warning
        case .monthly, .open: .accent
        }
    }
}

/// One goal in a list: a progress ring, its name, how much is saved and what it still takes.
/// VoiceOver reads it as one item. A done goal shows the day it was done instead of what it takes.
struct GoalRow: View {
    let goal: SavingsGoal
    /// When the goal was marked as done; nil while it is being saved for.
    var completedAt: Date?
    var now = Date()

    var body: some View {
        let status = goal.status(now: now)
        HStack(alignment: .center, spacing: Design.Spacing.md) {
            ProgressRing(verbatim: goal.name, progress: goal.fraction, tone: GoalText.tone(status), diameter: 44, lineWidth: 6)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: goal.name)
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(verbatim: GoalText.progress(goal))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Design.Palette.textPrimary)
                    .animatedNumber(goal.savedMinor)
                Text(verbatim: completedAt.map(GoalText.completed) ?? GoalText.status(status, targetDate: goal.targetDate))
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("goalRow")
    }
}

#if DEBUG
#Preview("Goal rows") {
    List {
        GoalRow(goal: SavingsGoal(name: "Holiday", targetMinor: 120_000, savedMinor: 30_000,
                                  targetDate: Calendar.current.date(byAdding: .month, value: 6, to: Date())))
        GoalRow(goal: SavingsGoal(name: "Rainy day fund", targetMinor: 50_000, savedMinor: 12_500))
        GoalRow(goal: SavingsGoal(name: "New bike", targetMinor: 85_000, savedMinor: 85_000))
        GoalRow(goal: SavingsGoal(name: "Concert", targetMinor: 18_000, savedMinor: 18_000), completedAt: Date())
        GoalRow(goal: SavingsGoal(name: "Laptop", targetMinor: 99_900, savedMinor: 10_000,
                                  targetDate: Calendar.current.date(byAdding: .day, value: -3, to: Date())))
    }
}
#endif
