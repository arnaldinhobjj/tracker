import SharedModels
import SwiftUI

/// Today's streak card: how many days in a row spending stayed within the daily allowance, the
/// best run, and the badges for reaching 7, 30 and 100 days.
struct StreakCard: View {
    let milestones: StreakMilestones

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 36

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }
    /// The streak as a share card (days and badges only). Nil with sample data, which is never shared.
    private var shareCard: ShareCardContent? {
        ShareCardContent.streak(milestones, isSampleData: SampleDataMode.isActive())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.md) {
            HStack(alignment: .top, spacing: Design.Spacing.sm) {
                summary
                Spacer(minLength: 0)
                if let shareCard {
                    ShareCardButton(content: shareCard, identifier: "shareStreak")
                        .foregroundStyle(Design.Palette.accent)
                }
            }
            badges
            Text(StreakCardText.status(milestones))
                .font(.caption)
                .foregroundStyle(Design.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("streakStatus")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Design.Spacing.sm)
    }

    /// The run so far and the best run, read by VoiceOver as one element.
    private var summary: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Design.Spacing.sm))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Design.Spacing.md))
        return layout {
            Image(systemName: "flame.fill")
                .font(.body.weight(.medium))
                .foregroundStyle(tone.color)
                .frame(width: iconSize, height: iconSize)
                .background(tone.color.opacity(0.12), in: RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous))
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text("Under-budget streak")
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
                Text(StreakCardText.days(milestones.currentDays))
                    .font(.system(.title2, design: .rounded, weight: .bold).monospacedDigit())
                    .foregroundStyle(Design.Palette.textPrimary)
                    .contentTransition(.numericText())
                Text(StreakCardText.best(milestones))
                    .font(.caption)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Under-budget streak")
        .accessibilityValue(Text(verbatim: "\(StreakCardText.days(milestones.currentDays)), \(StreakCardText.best(milestones))"))
        .accessibilityIdentifier("streakCard")
    }

    /// The flame is only decoration: the words under it say how the run stands.
    private var tone: Design.Tone {
        if !milestones.isTodaySafe { return .negative }
        return milestones.currentDays > 0 ? .accent : .neutral
    }

    private var badges: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Design.Spacing.sm))
            : AnyLayout(HStackLayout(spacing: Design.Spacing.sm))
        return layout {
            ForEach(milestones.badges) { badge in
                StreakBadgeView(badge: badge)
            }
        }
    }
}

/// One milestone: filled in once the best run has reached it.
private struct StreakBadgeView: View {
    let badge: StreakMilestones.Badge

    var body: some View {
        HStack(spacing: Design.Spacing.xs) {
            Image(systemName: badge.isEarned ? "rosette" : "lock")
                .imageScale(.small)
            Text(StreakCardText.days(badge.days))
                .lineLimit(1)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(badge.isEarned ? Design.Palette.textPrimary : Design.Palette.textSecondary)
        .padding(.horizontal, Design.Spacing.sm)
        .padding(.vertical, Design.Spacing.xs)
        .background(badge.isEarned ? Design.Palette.accentSoft : Design.Palette.nestedBackground,
                    in: RoundedRectangle(cornerRadius: Design.Radius.sm, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(badge.days)-day badge"))
        .accessibilityValue(badge.isEarned ? String(localized: "Earned") : String(localized: "Not earned yet"))
        .accessibilityIdentifier("streakBadge.\(badge.days)")
    }
}

/// The card's wording.
enum StreakCardText {
    /// "1 day", "5 days".
    static func days(_ count: Int) -> String {
        count == 1 ? String(localized: "1 day") : String(localized: "\(count) days")
    }

    /// "Best 12 days", or that this run is the best one.
    static func best(_ milestones: StreakMilestones) -> String {
        if milestones.isBestRun { return String(localized: "Your best run so far") }
        return String(localized: "Best \(days(milestones.bestDays))")
    }

    /// What it takes to keep the run going or reach the next badge.
    static func status(_ milestones: StreakMilestones) -> String {
        guard milestones.isTodaySafe else {
            return String(localized: "Today went over its allowance. A new streak can start tomorrow.")
        }
        guard milestones.currentDays > 0 else {
            return String(localized: "Stay within today's allowance to start a streak.")
        }
        guard let next = milestones.nextBadgeDays, let toGo = milestones.daysToNextBadge else {
            return String(localized: "All badges earned. Stay within today's allowance to keep the streak going.")
        }
        return toGo == 1 ? String(localized: "1 more day to the \(next)-day badge.")
                         : String(localized: "\(toGo) more days to the \(next)-day badge.")
    }
}

#if DEBUG
#Preview("Streak card") {
    List {
        StreakCard(milestones: StreakMilestones(currentDays: 12, bestDays: 34, isTodaySafe: true))
        StreakCard(milestones: StreakMilestones(currentDays: 0, bestDays: 0, isTodaySafe: true))
        StreakCard(milestones: StreakMilestones(currentDays: 0, bestDays: 8, isTodaySafe: false))
        StreakCard(milestones: StreakMilestones(currentDays: 120, bestDays: 120, isTodaySafe: true))
    }
}
#endif
