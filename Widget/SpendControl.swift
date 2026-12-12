import AppIntents
import SwiftUI
import WidgetKit

/// A control that opens DayLedger on Today. Controls are new in iOS 18: once added, this one can
/// sit in Control Centre, on the Lock Screen, or on the Action button. On iOS 17 it isn't offered
/// (see `DayLedgerWidgetBundle`).
@available(iOS 18.0, *)
struct SpendControl: ControlWidget {
    static let kind = "DayLedgerSpendControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenTodayIntent()) {
                // The same symbol as the app's Today tab.
                Label("Today's spending", systemImage: "sterlingsign.circle")
            }
        }
        .displayName("Today's spending")
        .description("Opens DayLedger on Today.")
    }
}

/// The widget extension's half of `OpenTodayIntent`. The system runs that intent inside the app
/// (it opens the app), where App/Intents/OpenTodayRoute.swift does the navigating, so there is
/// nothing to do here.
@MainActor
enum OpenTodayRoute {
    static func open() {}
}
