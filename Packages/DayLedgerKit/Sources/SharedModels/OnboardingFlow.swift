import Foundation

/// The screens shown before the tabs the first time DayLedger is opened.
public enum OnboardingStep: Int, CaseIterable, Sendable {
    /// What DayLedger does.
    case welcome
    /// Connect a bank (can be skipped).
    case connectBank
    /// Turn on the daily and weekly summaries (can be skipped).
    case summaries

    /// Whether the step offers "Not now".
    public var isSkippable: Bool { self != .welcome }
}

/// Where the user is in first-run onboarding, and the rule for showing it at all. Pure, so it can
/// be unit tested.
public struct OnboardingFlow: Equatable, Sendable {
    /// Launch argument that shows onboarding even in UI tests, which otherwise skip it.
    public static let launchArgument = "-UITestOnboarding"

    public private(set) var step: OnboardingStep
    /// True once the last step has been completed or skipped.
    public private(set) var isFinished = false

    public init(step: OnboardingStep = .welcome) {
        self.step = step
    }

    /// Moves on from the current step, whether it was completed or skipped. Finishes after the
    /// last one.
    public mutating func advance() {
        guard !isFinished else { return }
        if let next = OnboardingStep(rawValue: step.rawValue + 1) {
            step = next
        } else {
            isFinished = true
        }
    }

    /// Whether to show onboarding at launch.
    ///
    /// - Parameters:
    ///   - hasCompleted: onboarding was finished (or skipped through) on an earlier launch.
    ///   - isUITesting: launched by UI tests, which go straight to the tabs.
    ///   - arguments: the launch arguments; `launchArgument` asks for onboarding regardless.
    ///   - hasBankConnection: a bank is already connected, so this isn't a first run (someone who
    ///     used DayLedger before onboarding existed).
    public static func shouldShow(hasCompleted: Bool, isUITesting: Bool, arguments: [String], hasBankConnection: Bool) -> Bool {
        if arguments.contains(launchArgument) { return true }
        if isUITesting || hasCompleted || hasBankConnection { return false }
        return true
    }
}
