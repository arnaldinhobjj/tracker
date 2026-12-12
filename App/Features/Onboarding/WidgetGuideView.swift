import SharedModels
import SwiftUI
import WidgetKit

/// Keeps `WidgetGuideState` in `UserDefaults`, applies `WidgetGuidePolicy` and asks WidgetKit
/// whether a DayLedger widget is already installed. The root view shows `WidgetGuideView` as a
/// sheet when `shouldOffer` says so.
@MainActor
final class WidgetGuide {
    static let storageKey = "widgetGuide.state"
    /// UI tests pass this (with `-UITestMockData`) to see the guide straight away.
    static let uiTestArgument = "-UITestWidgetGuide"

    enum Mode: Equatable {
        /// Real use: a week of use, then only if no DayLedger widget is installed.
        case live
        /// UI tests, sample data and the developer account: never.
        case off
        /// UI tests that ask for the guide: once per launch, without waiting or asking WidgetKit.
        case uiTest
    }

    private let defaults: UserDefaults
    private let mode: Mode
    private let now: () -> Date
    private let installedKinds: () async -> [String]?
    private var offeredThisLaunch = false

    init(
        defaults: UserDefaults,
        mode: Mode,
        now: @escaping () -> Date = Date.init,
        installedKinds: @escaping () async -> [String]? = WidgetGuide.currentWidgetKinds
    ) {
        self.defaults = defaults
        self.mode = mode
        self.now = now
        self.installedKinds = installedKinds
    }

    /// The mode for this launch. Sample data is a demo: it must never prompt or teach.
    static func mode(environment: AppEnvironment, arguments: [String] = ProcessInfo.processInfo.arguments) -> Mode {
        if environment.isUITesting { return arguments.contains(uiTestArgument) ? .uiTest : .off }
        if SampleDataMode.isActive() || environment.account.isDeveloperAccount { return .off }
        return .live
    }

    private(set) var state: WidgetGuideState {
        get {
            guard let data = defaults.data(forKey: Self.storageKey),
                  let state = try? JSONDecoder().decode(WidgetGuideState.self, from: data) else {
                return WidgetGuideState()
            }
            return state
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: Self.storageKey)
            }
        }
    }

    /// Counts today's use and says whether to show the guide now. `earliestKnownUse` is the
    /// app's first open as another feature remembers it (the rating prompt's).
    func shouldOffer(earliestKnownUse: Date?) async -> Bool {
        switch mode {
        case .off:
            return false
        case .uiTest:
            return !offeredThisLaunch
        case .live:
            let current = now()
            state = WidgetGuidePolicy.registeringUse(state, at: current, earliestKnownUse: earliestKnownUse)
            guard !offeredThisLaunch, WidgetGuidePolicy.isDue(state, now: current) else { return false }
            // Without an answer from WidgetKit, stay quiet rather than teach someone who may know.
            guard let kinds = await installedKinds() else { return false }
            if WidgetGuidePolicy.hasDayLedgerWidget(installedKinds: kinds) {
                state = WidgetGuidePolicy.recordingWidgetFound(state)
                return false
            }
            return true
        }
    }

    /// Call when the sheet appears.
    func recordShown() {
        offeredThisLaunch = true
        guard mode == .live else { return }
        state = WidgetGuidePolicy.recordingShown(state, at: now())
    }

    /// Call when the sheet closes.
    func recordDismissal(dontShowAgain: Bool) {
        guard mode == .live else { return }
        state = WidgetGuidePolicy.recordingDismissal(state, dontShowAgain: dontShowAgain)
    }

    /// The kinds of the widgets on the Home Screen, Lock Screen and in StandBy, or nil if
    /// WidgetKit couldn't say.
    nonisolated static func currentWidgetKinds() async -> [String]? {
        await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let widgets): continuation.resume(returning: widgets.map(\.kind))
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
    }
}

/// "Add DayLedger to your Home Screen": previews of the widgets and how to add them.
struct WidgetGuideView: View {
    /// Called with `true` when "Don't show again" closed the sheet.
    let onClose: (_ dontShowAgain: Bool) -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Design.Spacing.xl) {
                    VStack(alignment: .leading, spacing: Design.Spacing.sm) {
                        Text("See today's spending without opening the app")
                            .font(.title2.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("DayLedger widgets show what you've spent today and your budget streak on your Home Screen and Lock Screen.")
                            .foregroundStyle(Design.Palette.textSecondary)
                    }

                    previews

                    DesignCard {
                        Text("Home Screen")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        GuideStep(number: 1, text: "Touch and hold an empty part of your Home Screen until the apps jiggle.")
                        GuideStep(number: 2, text: "Tap Edit, then Add Widget (or the + button).")
                        GuideStep(number: 3, text: "Search for DayLedger, choose a widget and size, then tap Add Widget.")
                    }

                    DesignCard {
                        Text("Lock Screen")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        GuideStep(number: 1, text: "Touch and hold your Lock Screen, then tap Customise.")
                        GuideStep(number: 2, text: "Choose Lock Screen, then tap the space below the time.")
                        GuideStep(number: 3, text: "Pick DayLedger from the list.")
                            .accessibilityIdentifier("widgetGuideLastStep")
                    }

                    VStack(spacing: Design.Spacing.sm) {
                        Button {
                            onClose(false)
                        } label: {
                            Text("Got it").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .accessibilityIdentifier("widgetGuideDone")

                        Button("Don't show again") { onClose(true) }
                            .frame(minHeight: Design.Size.minimumTapTarget)
                            .accessibilityIdentifier("widgetGuideDontShowAgain")
                    }
                }
                .padding(Design.Spacing.lg)
            }
            .background(Design.Palette.screenBackground)
            .navigationTitle("Widgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { onClose(false) }
                        .accessibilityIdentifier("widgetGuideClose")
                }
            }
        }
    }

    /// Look-alikes of the two widgets, with example figures (never the person's own).
    private var previews: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.sm) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Design.Spacing.lg) {
                    SpendWidgetPreview()
                    StreakWidgetPreview()
                }
                VStack(alignment: .leading, spacing: Design.Spacing.lg) {
                    SpendWidgetPreview()
                    StreakWidgetPreview()
                }
            }
            Text("Example figures. Your widgets show your own.")
                .font(.footnote)
                .foregroundStyle(Design.Palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Previews of the Today's spending and Budget streak widgets, with example figures."))
    }
}

private struct GuideStep: View {
    let number: Int
    let text: LocalizedStringKey

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Design.Spacing.md) {
            Text(verbatim: "\(number)")
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(Design.Palette.accent)
                .frame(minWidth: 20, alignment: .leading)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The shape of a small Home Screen widget.
private struct WidgetTile<Content: View>: View {
    @ViewBuilder let content: Content
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 150

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            content
        }
        .padding(Design.Spacing.lg)
        .frame(width: side, height: side, alignment: .topLeading)
        .background(Design.Palette.cardBackground, in: RoundedRectangle(cornerRadius: Design.Radius.xl, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
    }
}

private struct SpendWidgetPreview: View {
    var body: some View {
        WidgetTile {
            Text("Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Design.Palette.textSecondary)
            Text(verbatim: "£18.40")
                .font(.title2.weight(.bold).monospacedDigit())
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Spacer(minLength: 0)
            Text(verbatim: "Coffee · £3.20")
                .font(.caption2)
                .lineLimit(1)
            Text(verbatim: "Lunch · £8.70")
                .font(.caption2)
                .lineLimit(1)
        }
    }
}

private struct StreakWidgetPreview: View {
    var body: some View {
        WidgetTile {
            Text("Streak")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Design.Palette.textSecondary)
            Spacer(minLength: 0)
            ProgressRing("Budget streak", progress: 5.0 / 7.0, tone: .positive, diameter: 56, lineWidth: 7) {
                Text(verbatim: "5")
                    .font(.headline.monospacedDigit())
            }
            .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            Text("days under budget")
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

#if DEBUG
#Preview("Widget guide") {
    Color.clear.sheet(isPresented: .constant(true)) {
        WidgetGuideView { _ in }
    }
}

#Preview("Widget guide, largest text") {
    WidgetGuideView { _ in }
        .dynamicTypeSize(.accessibility3)
}
#endif
