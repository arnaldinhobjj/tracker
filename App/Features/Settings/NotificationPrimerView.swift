import SwiftUI

/// The short screen shown before the system's notification permission prompt: what DayLedger's
/// notifications are, and that the user stays in charge of them. The system prompt follows
/// "Continue"; "Not now" leaves everything off without using the prompt up.
struct NotificationPrimerView: View {
    let onContinue: () -> Void
    let onNotNow: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 44

    var body: some View {
        ScrollView {
            VStack(spacing: Design.Spacing.xl) {
                VStack(spacing: Design.Spacing.md) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: symbolSize))
                        .foregroundStyle(Design.Palette.accent)
                        .padding(Design.Spacing.lg)
                        .background(Design.Palette.accentSoft, in: RoundedRectangle(cornerRadius: Design.Radius.xl, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Notifications that earn their place")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Text("Next, iOS will ask whether DayLedger may send you notifications. Here's what you'd get.")
                        .foregroundStyle(Design.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.top, Design.Spacing.xxl)

                DesignCard {
                    point("clock", "Summaries when you want them",
                          "A daily and a weekly look at your spending, at the times you pick.")
                    Divider()
                    point("chart.pie", "Alerts worth knowing about",
                          "When a budget is nearly used up, or a large payment goes out.")
                    Divider()
                    point("moon", "Quiet when you need it",
                          "Set quiet hours and a weekly limit on alerts in Settings.")
                    Divider()
                    point("lock", "Made on this iPhone",
                          "Notifications are worked out from the data on your iPhone. Nothing is sent anywhere.")
                }
            }
            .padding(.horizontal, Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Design.Spacing.sm) {
                Button(action: onContinue) {
                    Text("Continue")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, Design.Spacing.xs)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("notificationPrimerContinue")
                Button("Not now", action: onNotNow)
                    .frame(minHeight: Design.Size.minimumTapTarget)
                    .accessibilityIdentifier("notificationPrimerNotNow")
            }
            .padding(.horizontal, Design.Spacing.lg)
            .padding(.vertical, Design.Spacing.sm)
            .background(Design.Palette.screenBackground)
        }
    }

    private func point(_ symbol: String, _ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: Design.Spacing.md) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Design.Palette.accent)
                .frame(minWidth: Design.Spacing.xxl)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(title).font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Notification primer") {
    NotificationPrimerView(onContinue: {}, onNotNow: {})
}
#endif
