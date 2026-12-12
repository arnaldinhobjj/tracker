import AppIntents
import Foundation
import SharedModels
import WidgetKit

/// The refresh button on the medium widget. The widget does no networking, so this re-reads the
/// snapshot the app last saved to the App Group and redraws: it catches the widget up with the app
/// (and rolls it over to a new day) without opening DayLedger. It can't fetch from the bank.
struct RefreshSpendWidgetIntent: AppIntent {
    static var title: LocalizedStringResource { "Refresh today's spending" }
    static var description: IntentDescription {
        IntentDescription("Redraws the DayLedger widget from the app's latest bank update.")
    }
    /// Only meaningful as the widget's button, so it stays out of Shortcuts and Siri.
    static var isDiscoverable: Bool { false }

    func perform() async throws -> some IntentResult {
        // WidgetKit reloads the widget after its own button's intent; this also covers other
        // instances of the widget on the Home Screen.
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshotStore.widgetKind)
        return .result()
    }
}

/// The links the widget opens DayLedger with.
enum WidgetLink {
    /// The whole widget: opens the app on Today.
    static let today = URL(string: "dayledger://today")!

    /// One row of the medium widget: `dayledger://today?transaction=<id>`, so the app can tell
    /// which transaction was tapped.
    static func transaction(id: String) -> URL {
        var components = URLComponents()
        components.scheme = "dayledger"
        components.host = "today"
        components.queryItems = [URLQueryItem(name: "transaction", value: id)]
        return components.url ?? today
    }
}
