import AppIntents

/// Opens DayLedger with the Add payment sheet over Today. This is what the "Add payment" Control
/// Centre control runs.
///
/// Like `OpenTodayIntent`, this file is compiled into the app as well as the widget extension
/// (see project.yml): the system runs `perform()` inside the app, where `AddPaymentRoute`
/// (App/Intents/AddPaymentIntent.swift) asks for the sheet. The widget extension has its own
/// `AddPaymentRoute` that does nothing (in AddPaymentControl.swift).
struct OpenAddPaymentIntent: AppIntent {
    static var title: LocalizedStringResource { "Add a cash payment" }
    static var description: IntentDescription {
        IntentDescription("Opens DayLedger on the form for adding a payment by hand.")
    }
    static var openAppWhenRun: Bool { true }
    /// Only the control runs it; Siri and Shortcuts have "Add a payment" (`AddPaymentIntent`).
    static var isDiscoverable: Bool { false }

    @MainActor
    func perform() async throws -> some IntentResult {
        AddPaymentRoute.open()
        return .result()
    }
}
