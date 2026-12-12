import SharedModels
import SwiftUI

extension AppEnvironment {
    static let onboardingCompletedKey = "onboarding.completed"

    /// Whether first-run onboarding was finished (or skipped through). Kept under its own key.
    var hasCompletedOnboarding: Bool {
        get { defaults.bool(forKey: Self.onboardingCompletedKey) }
        set { defaults.set(newValue, forKey: Self.onboardingCompletedKey) }
    }

    /// Whether this launch starts with onboarding (see `OnboardingFlow.shouldShow`).
    var shouldShowOnboarding: Bool {
        OnboardingFlow.shouldShow(
            hasCompleted: hasCompletedOnboarding,
            isUITesting: isUITesting,
            arguments: ProcessInfo.processInfo.arguments,
            hasBankConnection: !bankService.connections().isEmpty
        )
    }
}

/// The app's first screen: onboarding on the first launch, the app itself from then on.
struct FirstRunView: View {
    let environment: AppEnvironment
    @State private var showsOnboarding: Bool

    init(environment: AppEnvironment) {
        self.environment = environment
        _showsOnboarding = State(initialValue: environment.shouldShowOnboarding)
    }

    var body: some View {
        if showsOnboarding {
            OnboardingView(environment: environment) {
                environment.hasCompletedOnboarding = true
                withAnimation { showsOnboarding = false }
            }
            .transition(.opacity)
        } else {
            // The tabs are built only now, so they start with any bank connected during onboarding.
            AppGateView(environment: environment)
                .transition(.opacity)
                .onAppear {
                    // Someone who had a bank connected before onboarding existed never sees it,
                    // even if they disconnect later.
                    if !environment.hasCompletedOnboarding { environment.hasCompletedOnboarding = true }
                }
        }
    }
}
