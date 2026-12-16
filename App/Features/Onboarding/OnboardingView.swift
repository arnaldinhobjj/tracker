import AuthenticationServices
import SharedModels
import SwiftUI

/// First-run onboarding: what DayLedger does, connect a bank, turn on summaries. The last two can
/// be skipped; both stay available in Settings.
struct OnboardingView: View {
    let environment: AppEnvironment
    /// Called once the last step is completed or skipped.
    let onFinish: () -> Void

    @State private var flow = OnboardingFlow()
    @State private var bank: BankConnectionViewModel
    @State private var isTurningOnSummaries = false
    @State private var summariesWereRefused = false
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    init(environment: AppEnvironment, onFinish: @escaping () -> Void) {
        self.environment = environment
        self.onFinish = onFinish
        _bank = State(initialValue: BankConnectionViewModel(bank: environment.bankService, sync: environment.transactionSync))
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                page
                    .padding(.horizontal, 28)
                    .padding(.top, 56)
                    .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            // A new page starts at the top and slides in.
            .id(flow.step)
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))

            VStack(spacing: 12) {
                progressDots
                primaryButton
                if flow.step.isSkippable && !isStepDone {
                    Button("Not now") { advance() }
                        .accessibilityIdentifier("onboardingSkip")
                        .disabled(isBusy)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .background(Color(.systemBackground).ignoresSafeArea())
        .alert(item: $bank.error) { error in
            Alert(title: Text(error.title), message: Text(error.message))
        }
    }

    // MARK: Pages

    @ViewBuilder
    private var page: some View {
        switch flow.step {
        case .welcome:
            OnboardingPage(
                systemImage: "sterlingsign.circle.fill",
                title: "Welcome to DayLedger",
                message: "More than a list of what you spent: budgets, a forecast to payday, goals and recaps, from your bank's payments."
            ) {
                OnboardingPoint(systemImage: "chart.pie", text: "Budgets that roll what's left into next month, with a daily allowance.")
                OnboardingPoint(systemImage: "calendar.badge.clock", text: "What you'll have left before payday, with your bills counted.")
                OnboardingPoint(systemImage: "target", text: "Savings goals, plus a recap of every month and year.")
                OnboardingPoint(systemImage: "lock.shield", text: "Private by default: your data stays on your iPhone. No account needed.")
            }
        case .connectBank:
            OnboardingPage(
                systemImage: "building.columns.fill",
                title: "Connect your bank",
                message: "DayLedger reads your payments so you don't have to type them in."
            ) {
                if bankIsConnected {
                    OnboardingPoint(systemImage: "checkmark.circle.fill", text: "Your bank is connected.")
                        .accessibilityIdentifier("onboardingBankConnected")
                } else {
                    OnboardingPoint(systemImage: "eye", text: "Read-only access: DayLedger can never move your money.")
                    OnboardingPoint(systemImage: "checkmark.shield",
                                    text: "Through TrueLayer, an FCA-authorised Open Banking provider. Your bank login details never pass through the app.")
                    OnboardingPoint(systemImage: "gearshape", text: "You can connect or disconnect a bank at any time in Settings.")
                }
            }
        case .summaries:
            OnboardingPage(
                systemImage: "bell.badge.fill",
                title: "Get your spending summaries",
                message: "A short notification, so you know where you stand without opening the app."
            ) {
                OnboardingPoint(systemImage: "sun.max", text: "A daily summary says what you've spent that day.")
                OnboardingPoint(systemImage: "calendar.badge.clock",
                                text: "A weekly summary comes on Sunday evening and compares the week with the one before.")
                if summariesWereRefused {
                    OnboardingPoint(systemImage: "bell.slash",
                                    text: "Notifications are off for DayLedger. Turn them on in the Settings app → DayLedger → Notifications.")
                } else {
                    OnboardingPoint(systemImage: "gearshape", text: "Change the time, or turn them off, in Settings.")
                }
            }
        }
    }

    private var progressDots: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases, id: \.self) { step in
                Circle()
                    .fill(step == flow.step ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.bottom, 4)
        .accessibilityElement()
        .accessibilityLabel("Step \(flow.step.rawValue + 1) of \(OnboardingStep.allCases.count)")
    }

    // MARK: Actions

    private var bankIsConnected: Bool { !bank.connections.isEmpty }

    private var isBusy: Bool { bank.isConnecting || isTurningOnSummaries }

    /// The step's own action is finished (or can't be done), so the main button just moves on.
    private var isStepDone: Bool {
        switch flow.step {
        case .welcome: return true
        case .connectBank: return bankIsConnected
        case .summaries: return summariesWereRefused
        }
    }

    private var primaryTitle: LocalizedStringKey {
        if isStepDone { return "Continue" }
        switch flow.step {
        case .welcome: return "Continue"
        case .connectBank: return "Connect a bank"
        case .summaries: return "Turn on summaries"
        }
    }

    private var primaryButton: some View {
        Button {
            primaryAction()
        } label: {
            Group {
                if isBusy {
                    ProgressView()
                } else {
                    Text(primaryTitle)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        // Without bank credentials in this build there is nothing to connect to: only "Not now".
        .disabled(isBusy || (flow.step == .connectBank && !bankIsConnected && !bank.isConfigured))
        .accessibilityIdentifier("onboardingPrimary")
    }

    private func primaryAction() {
        if isStepDone {
            advance()
            return
        }
        switch flow.step {
        case .welcome:
            advance()
        case .connectBank:
            Task {
                await bank.connect(using: webAuthenticationSession)
                if bankIsConnected { environment.widgetPublisher.publish() }
            }
        case .summaries:
            Task { await turnOnSummaries() }
        }
    }

    private func turnOnSummaries() async {
        isTurningOnSummaries = true
        defer { isTurningOnSummaries = false }
        // Both ask for the same notification permission; if it's refused, the second isn't tried.
        guard await environment.dailySummary.setEnabled(true) else {
            summariesWereRefused = true
            return
        }
        await environment.weeklySummary.setEnabled(true)
        advance()
    }

    private func advance() {
        withAnimation { flow.advance() }
        if flow.isFinished { onFinish() }
    }
}

/// One onboarding screen: a symbol, a title, a line of explanation and a few points.
private struct OnboardingPage<Points: View>: View {
    let systemImage: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    @ViewBuilder let points: Points

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: systemImage)
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 20) {
                points
            }
            .padding(.top, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct OnboardingPoint: View {
    let systemImage: String
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.tint)
                .frame(width: 32)
                .accessibilityHidden(true)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
