import AppIntents

/// Opens DayLedger on Today. This is what the Control Centre control runs.
///
/// A control's button can only bring the app forward through an intent that is part of the app
/// as well as the widget extension, so this file is compiled into both (see project.yml). The
/// system runs `perform()` inside the app, where `OpenTodayRoute` switches to the Today tab.
/// The widget extension has its own `OpenTodayRoute` that does nothing (in SpendControl.swift).
struct OpenTodayIntent: AppIntent {
    static var title: LocalizedStringResource { "Open today's spending" }
    static var description: IntentDescription {
        IntentDescription("Opens DayLedger on Today: what you've spent and your latest transactions.")
    }
    static var openAppWhenRun: Bool { true }

    @MainActor
    func perform() async throws -> some IntentResult {
        OpenTodayRoute.open()
        return .result()
    }
}
