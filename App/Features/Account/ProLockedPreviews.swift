import SwiftUI

/// What a locked preview offers for the current `ProAccess`. Pure, so it can be unit tested.
enum ProPreviewAction: Equatable {
    /// Signed out: the button opens sign-in (the paywall follows it).
    case signIn
    /// Signed in without a subscription: the button opens the paywall.
    case paywall
    /// Still asking about the subscription. No sample is shown, so a subscriber never sees a
    /// locked preview flash by while their plan loads.
    case checking
    /// This build can't offer Pro: a line says so, with no sample and no button.
    case unavailable

    /// Nil when Pro is already unlocked and there is nothing to preview.
    init?(access: ProAccess) {
        switch access {
        case .available: return nil
        case .signInRequired: self = .signIn
        case .subscriptionRequired: self = .paywall
        case .checking: self = .checking
        case .unavailable: self = .unavailable
        }
    }

    /// Whether the example and its button are shown.
    var showsSample: Bool { self == .signIn || self == .paywall }
}

/// A Pro feature a free user has met: an example of what it gives (marked as an example, and
/// optionally blurred), one line on what Pro adds, and a button that opens the paywall (or
/// sign-in first, when signed out). Made for a row of a `Form` or `List`.
///
/// ```swift
/// LockedProPreview(environment: environment, title: "Ask about your spending",
///                  message: "DayLedger Pro answers questions from your monthly totals.") {
///     Text("An example answer")
/// }
/// ```
///
/// The example is decoration: VoiceOver skips it and reads the title, the message and the button.
struct LockedProPreview<Sample: View>: View {
    private let environment: AppEnvironment
    private let title: LocalizedStringKey
    private let message: LocalizedStringKey
    private let isBlurred: Bool
    private let identifier: String
    private let sample: Sample

    @ScaledMetric(relativeTo: .body) private var blurRadius: CGFloat = 5

    /// - Parameters:
    ///   - title: The feature's name, for example "Ask about your spending".
    ///   - message: One sentence on what Pro adds here.
    ///   - isBlurred: Blurs the example so it reads as a locked result, not as the user's own data.
    ///   - identifier: The accessibility identifier of the whole preview.
    ///   - sample: The example content, laid out top to bottom.
    init(
        environment: AppEnvironment,
        title: LocalizedStringKey,
        message: LocalizedStringKey,
        isBlurred: Bool = true,
        identifier: String,
        @ViewBuilder sample: () -> Sample
    ) {
        self.environment = environment
        self.title = title
        self.message = message
        self.isBlurred = isBlurred
        self.identifier = identifier
        self.sample = sample()
    }

    var body: some View {
        switch ProPreviewAction(access: environment.proAccess) {
        case nil:
            EmptyView()
        case .checking:
            HStack(spacing: Design.Spacing.sm) {
                ProgressView()
                Text("Checking your plan…")
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .accessibilityElement(children: .combine)
        case .unavailable:
            Text("DayLedger Pro isn't available in this build.")
                .font(.footnote)
                .foregroundStyle(Design.Palette.textSecondary)
        case .signIn:
            preview(buttonTitle: "Sign in to get DayLedger Pro", buttonIdentifier: "proPreviewSignIn")
        case .paywall:
            preview(buttonTitle: "See DayLedger Pro", buttonIdentifier: "proPreviewPaywall")
        }
    }

    private func preview(buttonTitle: LocalizedStringKey, buttonIdentifier: String) -> some View {
        VStack(alignment: .leading, spacing: Design.Spacing.md) {
            sampleSurface
            VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Design.Palette.textPrimary)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Design.Palette.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Button {
                environment.requestPro()
            } label: {
                Text(buttonTitle)
                    .frame(maxWidth: .infinity, minHeight: Design.Size.minimumTapTarget - 2 * Design.Spacing.sm)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier(buttonIdentifier)
        }
        .padding(.vertical, Design.Spacing.sm)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }

    /// The example on a nested surface, with an "Example" badge that stays sharp.
    private var sampleSurface: some View {
        let shape = RoundedRectangle(cornerRadius: Design.Radius.md, style: .continuous)
        return VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            HStack(spacing: Design.Spacing.xs) {
                Image(systemName: "lock.fill")
                Text("Example")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Design.Palette.accent)
            .padding(.horizontal, Design.Spacing.sm)
            .padding(.vertical, Design.Spacing.xs)
            .background(Design.Palette.accentSoft, in: Capsule())

            VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                sample
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .blur(radius: isBlurred ? blurRadius : 0)
        }
        .padding(Design.Spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Design.Palette.nestedBackground, in: shape)
        .clipShape(shape)
        // An example only: nothing in it can be tapped, selected or read out.
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The locked preview of DayLedger AI: an example question with a blurred example answer.
struct LockedAIAnswerPreview: View {
    let environment: AppEnvironment

    var body: some View {
        LockedProPreview(
            environment: environment,
            title: "Ask about your spending",
            message: "DayLedger Pro answers questions and writes a monthly review from your totals per category. Transactions and accounts are never sent.",
            identifier: "lockedAIPreview"
        ) {
            ProPreviewSample.AIAnswer()
        }
    }
}

/// The locked preview of cloud sync: a short example of the same ledger on two devices.
struct LockedSyncPreview: View {
    let environment: AppEnvironment

    var body: some View {
        LockedProPreview(
            environment: environment,
            title: "Your ledger on every device",
            message: "DayLedger Pro uploads your ledger end-to-end encrypted, so your iPhone and iPad stay in step and a new iPhone picks up where you left off.",
            isBlurred: false,
            identifier: "lockedSyncPreview"
        ) {
            ProPreviewSample.Sync()
        }
    }
}

/// The example content of the locked previews. None of it is the user's data.
enum ProPreviewSample {
    /// An example question (sharp, so it is clear what is being shown) and its answer (blurred by
    /// `LockedProPreview`).
    struct AIAnswer: View {
        var body: some View {
            Text("Where did most of my money go last month?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Design.Palette.textPrimary)
            Text("Groceries came first, about a third of the month and a little above your budget. Eating out was next and fell compared with the month before. Transport stayed level, so most of the change came from two large grocery weeks.")
                .font(.subheadline)
                .foregroundStyle(Design.Palette.textPrimary)
        }
    }

    /// Two devices showing the same ledger, and the encryption line.
    struct Sync: View {
        var body: some View {
            row("iPhone", detail: "Synced just now", systemImage: "iphone")
            row("iPad", detail: "Synced 2 minutes ago", systemImage: "ipad")
            Label("End-to-end encrypted", systemImage: "lock.icloud")
                .font(.footnote)
                .foregroundStyle(Design.Palette.textSecondary)
        }

        private func row(_ name: LocalizedStringKey, detail: LocalizedStringKey, systemImage: String) -> some View {
            HStack(spacing: Design.Spacing.md) {
                Image(systemName: systemImage)
                    .foregroundStyle(Design.Palette.accent)
                VStack(alignment: .leading, spacing: Design.Spacing.xxs) {
                    Text(name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Design.Palette.textPrimary)
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Design.Palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Design.Palette.positive)
            }
        }
    }
}

#if DEBUG
private struct ProPreviewSamplesPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.Spacing.lg) {
                DesignCard {
                    ProPreviewSample.AIAnswer()
                }
                DesignCard {
                    ProPreviewSample.Sync()
                }
            }
            .padding(Design.Spacing.lg)
        }
        .background(Design.Palette.screenBackground)
    }
}

#Preview("Pro preview samples, light") {
    ProPreviewSamplesPreview()
}

#Preview("Pro preview samples, dark") {
    ProPreviewSamplesPreview().preferredColorScheme(.dark)
}

#Preview("Pro preview samples, largest text") {
    ProPreviewSamplesPreview().dynamicTypeSize(.accessibility5)
}
#endif
