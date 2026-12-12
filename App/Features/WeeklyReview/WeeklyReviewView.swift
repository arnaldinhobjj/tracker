import SharedModels
import SwiftUI

/// The weekly review: three short steps opened from the weekly summary notification. Payments
/// still in "Other" (sorted with one tap), budgets close to their limit, and savings goals.
/// Every step can be skipped, and the review can be closed at any point.
struct WeeklyReviewView: View {
    @State var model: WeeklyReviewModel
    @Environment(\.dismiss) private var dismiss

    init(model: WeeklyReviewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Design.Spacing.lg) {
                    WeeklyReviewStepHeader(progress: model.progress, week: model.week)
                    stepContent
                }
                .padding(Design.Spacing.lg)
            }
            .background(Design.Palette.screenBackground)
            .navigationTitle("Weekly review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("weeklyReview.close")
                }
            }
            .safeAreaInset(edge: .bottom) {
                WeeklyReviewButtons(progress: model.progress, next: { model.next() }, skip: { model.skip() },
                                    back: { model.back() })
            }
            .onChange(of: model.progress.isFinished) { _, finished in
                if finished { dismiss() }
            }
            .alert(item: $model.error) { error in
                Alert(title: Text(error.title), message: Text(error.message))
            }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.progress.step {
        case .otherPayments:
            WeeklyReviewPaymentsStep(model: model)
        case .budgets:
            WeeklyReviewBudgetsStep(budgets: model.budgets, budgetCount: model.budgetCount)
        case .goals:
            WeeklyReviewGoalsStep(goals: model.goals)
        }
    }
}

// MARK: - Header and buttons

/// "Step 1 of 3", the step's title and what it is for.
private struct WeeklyReviewStepHeader: View {
    let progress: WeeklyReviewProgress
    let week: DateInterval

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            Text("Step \(progress.stepNumber) of \(progress.stepCount)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.accent)
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .foregroundStyle(Design.Palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var title: String {
        switch progress.step {
        case .otherPayments: return String(localized: "Payments in Other")
        case .budgets: return String(localized: "Budgets close to their limit")
        case .goals: return String(localized: "Savings goals")
        }
    }

    private var subtitle: String {
        switch progress.step {
        case .otherPayments:
            // The last day shown is the last day of the week, not the midnight after it.
            let lastDay = week.end.addingTimeInterval(-1)
            let from = week.start.formatted(.dateTime.day().month(.abbreviated))
            let to = lastDay.formatted(.dateTime.day().month(.abbreviated))
            return String(localized: "From \(from) to \(to). Give each one a category so your totals and budgets are right.")
        case .budgets:
            return String(localized: "This month's budgets that are at 80% or more.")
        case .goals:
            return String(localized: "How far along each goal is.")
        }
    }
}

/// Next (Done on the last step), with Back and Skip under it.
private struct WeeklyReviewButtons: View {
    let progress: WeeklyReviewProgress
    let next: () -> Void
    let skip: () -> Void
    let back: () -> Void

    var body: some View {
        VStack(spacing: Design.Spacing.sm) {
            Button(action: next) {
                Text(progress.isLastStep ? "Done" : "Next")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Design.Spacing.xs)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .accessibilityIdentifier("weeklyReview.next")

            HStack {
                if !progress.isFirstStep {
                    Button("Back", action: back)
                        .accessibilityIdentifier("weeklyReview.back")
                }
                Spacer(minLength: Design.Spacing.md)
                Button("Skip this step", action: skip)
                    .accessibilityIdentifier("weeklyReview.skip")
            }
            .frame(minHeight: Design.Size.minimumTapTarget)
        }
        .padding(.horizontal, Design.Spacing.lg)
        .padding(.vertical, Design.Spacing.sm)
        .background(.bar)
    }
}

/// What a step shows when there is nothing to look at.
private struct WeeklyReviewAllClear: View {
    let systemImage: String
    let text: String

    var body: some View {
        DesignCard {
            Label {
                Text(text)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(Design.Palette.positive)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weeklyReview.allClear")
    }
}

// MARK: - Step 1: payments in Other

private struct WeeklyReviewPaymentsStep: View {
    let model: WeeklyReviewModel

    var body: some View {
        if model.payments.isEmpty {
            WeeklyReviewAllClear(systemImage: "checkmark.circle", text: String(localized: "Nothing is in Other this week."))
        } else {
            ForEach(model.payments) { payment in
                WeeklyReviewPaymentCard(payment: payment) { category in
                    model.setCategory(category, for: payment)
                }
            }
            if model.paymentsNotListed > 0 {
                Text("\(model.paymentsNotListed) more are in Other this week. They are in All transactions.")
                    .font(.footnote)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
        }
    }
}

/// One payment with a menu of categories. Once sorted it shows the category it went to.
private struct WeeklyReviewPaymentCard: View {
    let payment: BankTransaction
    let choose: (SpendCategory) -> Void

    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 36

    private var isSorted: Bool { payment.category != .other }

    var body: some View {
        DesignCard {
            HStack(spacing: Design.Spacing.md) {
                // Decoration: the merchant and category are written beside it.
                MerchantAvatarView(merchant: payment.merchant, category: payment.category, diameter: avatarSize)
                VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                    Text(verbatim: payment.merchant)
                    Text(payment.timestamp.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
                Spacer(minLength: Design.Spacing.sm)
                Text(verbatim: MoneyFormatting.signedString(for: payment))
                    .font(.body.monospacedDigit())
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("weeklyReview.payment")

            Menu {
                ForEach(WeeklyReviewModel.categories, id: \.self) { category in
                    Button {
                        choose(category)
                    } label: {
                        Label(category.displayName, systemImage: category.symbolName)
                    }
                }
            } label: {
                Label {
                    Text(isSorted ? String(localized: "Moved to \(payment.category.displayName)") : String(localized: "Choose a category"))
                } icon: {
                    Image(systemName: isSorted ? "checkmark.circle.fill" : "tag")
                }
                .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget, alignment: .leading)
            }
            .accessibilityIdentifier("weeklyReview.chooseCategory")
        }
    }
}

// MARK: - Step 2: budgets

private struct WeeklyReviewBudgetsStep: View {
    let budgets: [BudgetStatus]
    let budgetCount: Int

    var body: some View {
        if budgets.isEmpty {
            WeeklyReviewAllClear(
                systemImage: budgetCount == 0 ? "info.circle" : "checkmark.circle",
                text: budgetCount == 0
                    ? String(localized: "You haven't set any budgets. You can set them on Insights.")
                    : String(localized: "All your budgets are below 80% this month."))
        } else {
            ForEach(budgets) { status in
                WeeklyReviewBudgetCard(status: status)
            }
        }
    }
}

private struct WeeklyReviewBudgetCard: View {
    let status: BudgetStatus

    private var isOver: Bool { status.level == .over }

    private var amounts: String {
        let spent = MoneyFormatting.string(minorUnits: status.spentMinor)
        let limit = MoneyFormatting.string(minorUnits: status.limitMinor)
        return String(localized: "\(spent) of \(limit) spent")
    }

    private var verdict: String {
        if isOver {
            return String(localized: "\(MoneyFormatting.string(minorUnits: -status.remainingMinor)) over")
        }
        return String(localized: "\(MoneyFormatting.string(minorUnits: status.remainingMinor)) left")
    }

    var body: some View {
        HStack(spacing: Design.Spacing.md) {
            ProgressRing(verbatim: status.category.displayName, progress: status.fraction, tone: isOver ? .negative : .warning,
                         diameter: 44, lineWidth: 6)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: status.category.displayName)
                    .font(.body.weight(.semibold))
                Text(verbatim: amounts)
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
                // The words say whether it is over; the colour only backs them up.
                Text(verbatim: verdict)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isOver ? Design.Palette.negative : Design.Palette.warning)
            }
            Spacer(minLength: 0)
        }
        .designCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weeklyReview.budget")
    }
}

// MARK: - Step 3: goals

private struct WeeklyReviewGoalsStep: View {
    let goals: [SavingsGoal]

    var body: some View {
        if goals.isEmpty {
            WeeklyReviewAllClear(systemImage: "info.circle", text: String(localized: "You have no savings goals yet."))
        } else {
            ForEach(goals) { goal in
                WeeklyReviewGoalCard(goal: goal)
            }
        }
    }
}

private struct WeeklyReviewGoalCard: View {
    let goal: SavingsGoal

    private var amounts: String {
        let saved = MoneyFormatting.string(minorUnits: max(0, goal.savedMinor))
        let target = MoneyFormatting.string(minorUnits: goal.targetMinor)
        return String(localized: "\(saved) of \(target) saved")
    }

    /// Where the goal stands: reached, late, what it takes each month, or what is left.
    private var standing: (text: String, tone: Design.Tone) {
        let left = MoneyFormatting.string(minorUnits: goal.remainingMinor)
        if goal.isReached {
            return (String(localized: "Reached"), .positive)
        }
        if goal.isOverdue() {
            return (String(localized: "Past its target date, \(left) to go"), .warning)
        }
        if let monthly = goal.monthlyAmountNeededMinor(), let date = goal.targetDate {
            let day = date.formatted(date: .abbreviated, time: .omitted)
            return (String(localized: "\(MoneyFormatting.string(minorUnits: monthly)) a month to reach it by \(day)"), .neutral)
        }
        return (String(localized: "\(left) to go"), .neutral)
    }

    var body: some View {
        let standing = self.standing
        HStack(spacing: Design.Spacing.md) {
            ProgressRing(verbatim: goal.name, progress: goal.fraction, tone: goal.isReached ? .positive : .accent,
                         diameter: 44, lineWidth: 6)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(verbatim: goal.name)
                    .font(.body.weight(.semibold))
                Text(verbatim: amounts)
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
                Text(verbatim: standing.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(standing.tone.color)
            }
            Spacer(minLength: 0)
        }
        .designCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("weeklyReview.goal")
    }
}
