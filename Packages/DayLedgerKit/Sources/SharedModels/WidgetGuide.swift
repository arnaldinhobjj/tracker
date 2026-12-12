import Foundation

/// What the app remembers about the "Add a DayLedger widget" guide. Stored by the app under its
/// own key, never in `AppSettings`, so resetting settings doesn't bring the guide back.
public struct WidgetGuideState: Codable, Equatable, Sendable {
    /// The earliest known day of use: the guide waits a week from here.
    public var firstUse: Date?
    /// How many times the guide has been shown.
    public var timesShown = 0
    /// When it was last shown.
    public var lastShown: Date?
    /// Never show it again: the person chose "Don't show again", or a DayLedger widget was found.
    public var isFinished = false

    public init(firstUse: Date? = nil, timesShown: Int = 0, lastShown: Date? = nil, isFinished: Bool = false) {
        self.firstUse = firstUse
        self.timesShown = timesShown
        self.lastShown = lastShown
        self.isFinished = isFinished
    }
}

/// Decides when to show the widget guide. Pure: no clock, storage or WidgetKit.
///
/// Rules:
/// - only after a week of use;
/// - never once a DayLedger widget is installed (the caller checks WidgetKit and says so);
/// - "Don't show again" stops it for good;
/// - closing it any other way allows one more showing, two weeks later, and then it stops.
public enum WidgetGuidePolicy {
    public static let useBeforeShowing: TimeInterval = 7 * 24 * 60 * 60
    public static let gapBeforeShowingAgain: TimeInterval = 14 * 24 * 60 * 60
    public static let maxTimesShown = 2

    /// The widget kinds that count as "a DayLedger widget is installed". Controls (Control
    /// Centre, the Action button) are not widgets and aren't listed by WidgetKit's configurations.
    public static let widgetKinds: Set<String> = [WidgetSnapshotStore.widgetKind, WidgetSnapshotStore.streakWidgetKind]

    /// Whether any of the installed widget kinds is one of DayLedger's.
    public static func hasDayLedgerWidget(installedKinds: [String]) -> Bool {
        installedKinds.contains { widgetKinds.contains($0) }
    }

    /// The state after the app was used at `now`. `earliestKnownUse` is an older first-open date
    /// kept by another feature, so people who had the app before this guide existed don't wait
    /// another week.
    public static func registeringUse(_ state: WidgetGuideState, at now: Date, earliestKnownUse: Date? = nil) -> WidgetGuideState {
        var state = state
        let candidates = [state.firstUse, earliestKnownUse, now].compactMap { $0 }
        state.firstUse = candidates.min()
        return state
    }

    /// Whether it is time to look for installed widgets and, if there are none, show the guide.
    public static func isDue(_ state: WidgetGuideState, now: Date) -> Bool {
        guard !state.isFinished, state.timesShown < maxTimesShown,
              let firstUse = state.firstUse, now.timeIntervalSince(firstUse) >= useBeforeShowing else { return false }
        if let last = state.lastShown {
            // A clock set backwards counts as too soon rather than as long ago.
            return now >= last && now.timeIntervalSince(last) >= gapBeforeShowingAgain
        }
        return true
    }

    /// The state after the guide appeared at `now`.
    public static func recordingShown(_ state: WidgetGuideState, at now: Date) -> WidgetGuideState {
        var state = state
        state.timesShown += 1
        state.lastShown = now
        if state.timesShown >= maxTimesShown { state.isFinished = true }
        return state
    }

    /// The state after the guide was closed; `dontShowAgain` when that button closed it.
    public static func recordingDismissal(_ state: WidgetGuideState, dontShowAgain: Bool) -> WidgetGuideState {
        var state = state
        if dontShowAgain { state.isFinished = true }
        return state
    }

    /// The state after WidgetKit reported a DayLedger widget: the guide has nothing left to teach.
    public static func recordingWidgetFound(_ state: WidgetGuideState) -> WidgetGuideState {
        var state = state
        state.isFinished = true
        return state
    }
}
