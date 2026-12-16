import SharedModels
import SwiftUI

/// One goal's page: how far along it is, what it still takes and how much to put aside each
/// month, with buttons to add money, edit it and delete it. The ring fills up as the page opens and
/// the figures roll to their new values when money is added (neither with Reduce Motion).
///
/// When money takes the goal to its target, sparkles burst from the ring (not with Reduce Motion;
/// VoiceOver says "Goal reached") and the page offers "Mark as done", which moves the goal to the
/// list's Completed section. A done goal's page says when it was done and can move it back.
struct GoalDetailView: View {
    let model: GoalsModel
    let goalID: String
    /// Last month's payments for the round-ups idea; nil leaves it out.
    var roundUpsSource: RoundUpsSource?

    @Environment(\.dismiss) private var dismiss
    @State private var isAddingMoney = false
    @State private var isEditing = false
    @State private var isConfirmingDelete = false
    /// Counts celebrations, so each one starts a fresh burst.
    @State private var celebration = 0
    @State private var isCelebrating = false
    @State private var roundUps: RoundUps?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .onChange(of: model.justReachedGoalID, initial: true) { _, id in
            guard id == goalID else { return }
            model.justReachedGoalID = nil
            celebrate()
        }
    }

    private func celebrate() {
        AccessibilityNotification.Announcement(String(localized: "Goal reached")).post()
        guard !reduceMotion else { return }
        celebration += 1
        let started = celebration
        Task { @MainActor in
            // Let the Add money sheet finish sliding away first, so the burst is seen.
            try? await Task.sleep(for: .milliseconds(450))
            guard started == celebration else { return }
            isCelebrating = true
            try? await Task.sleep(for: .milliseconds(1400))
            if started == celebration { isCelebrating = false }
        }
    }

    private func page(for goal: SavingsGoal) -> some View {
        let status = goal.status()
        let completedAt = model.completedDate(id: goal.id)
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
                    .overlay {
                        if isCelebrating {
                            GoalCelebrationBurst()
                                .id(celebration)
                        }
                    }
                    .accessibilityIdentifier("goalProgress")
                    Text(verbatim: completedAt.map(GoalText.completed) ?? GoalText.status(status, targetDate: goal.targetDate))
                        .font(.subheadline)
                        .foregroundStyle(Design.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .animatedNumber(status)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("goalStatus")
                    if completedAt == nil {
                        if goal.isReached {
                            reachedCard(for: goal)
                        }
                        // Once reached, "Mark as done" is the main button and this one steps back.
                        if goal.isReached {
                            addMoneyButton.buttonStyle(.bordered)
                        } else {
                            addMoneyButton.buttonStyle(.borderedProminent)
                        }
                    }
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

            if completedAt == nil, let roundUps, roundUps.totalMinor > 0, let roundUpsSource {
                RoundUpsSection(model: model, goalID: goal.id, roundUps: roundUps, defaults: roundUpsSource.defaults)
            }

            Section {
                if completedAt != nil {
                    Button("Move back to goals") { model.moveBack(id: goal.id) }
                        .accessibilityIdentifier("moveGoalBack")
                }
                Button("Delete goal", role: .destructive) { isConfirmingDelete = true }
                    .accessibilityIdentifier("deleteGoal")
            } footer: {
                if completedAt != nil {
                    Text("Moving it back puts it with the goals you're saving for, and on the Goals card.")
                }
            }
        }
        .navigationTitle(Text(verbatim: goal.name))
        .task { roundUps = roundUpsSource?.lastMonth() }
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

    private var addMoneyButton: some View {
        Button {
            isAddingMoney = true
        } label: {
            Label("Add money", systemImage: "plus.circle.fill")
                .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget - Design.Spacing.lg)
        }
        .accessibilityIdentifier("addMoney")
    }

    /// "You did it!" with the "Mark as done" button, while a reached goal is still in the list.
    private func reachedCard(for goal: SavingsGoal) -> some View {
        VStack(spacing: Design.Spacing.sm) {
            Label("You did it!", systemImage: "party.popper.fill")
                .font(.headline)
                .foregroundStyle(Design.Palette.positive)
            Text("You've saved what \(goal.name) takes. Mark it as done to move it to Completed.")
                .font(.subheadline)
                .foregroundStyle(Design.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                withAnimation(Design.Motion.animation(Design.Motion.content, reduceMotion: reduceMotion)) {
                    _ = model.markDone(id: goal.id)
                }
            } label: {
                Label("Mark as done", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget - Design.Spacing.lg)
            }
            .buttonStyle(.borderedProminent)
            .tint(Design.Palette.positive)
            .accessibilityIdentifier("markGoalDone")
        }
        .padding(Design.Spacing.lg)
        .frame(maxWidth: .infinity)
        .background(Design.Palette.positive.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goalReachedCard")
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

/// Sparkles that fly out from a goal's ring and fade, once, when it reaches its target. Only
/// shown with Reduce Motion off; hidden from VoiceOver (the page announces "Goal reached").
private struct GoalCelebrationBurst: View {
    private static let count = 14
    private static let colours = [Design.Palette.positive, Design.Palette.accent, Design.Palette.warning]
    @State private var spread = false
    @State private var faded = false

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { index in
                let angle = Double(index) / Double(Self.count) * 2 * .pi
                let distance: CGFloat = index.isMultiple(of: 2) ? 120 : 92
                Image(systemName: index.isMultiple(of: 3) ? "star.fill" : "sparkle")
                    .font(.system(size: index.isMultiple(of: 2) ? 18 : 13, weight: .bold))
                    .foregroundStyle(Self.colours[index % Self.colours.count])
                    .rotationEffect(.degrees(spread ? 180 : 0))
                    .scaleEffect(spread ? 1 : 0.2)
                    .offset(x: spread ? cos(angle) * distance : 0, y: spread ? sin(angle) * distance : 0)
            }
        }
        .opacity(faded ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) { spread = true }
            withAnimation(.easeIn(duration: 0.5).delay(0.75)) { faded = true }
        }
    }
}
