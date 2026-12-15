import AppIntents
import SwiftUI
import WidgetKit

/// A control that opens DayLedger on the Add payment form, for a cash payment the bank will never
/// see. Like `SpendControl` it can sit in Control Centre, on the Lock Screen or on the Action
/// button, from iOS 18 (see `DayLedgerWidgetBundle`).
@available(iOS 18.0, *)
struct AddPaymentControl: ControlWidget {
    static let kind = "DayLedgerAddPaymentControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenAddPaymentIntent()) {
                Label("Add payment", systemImage: "plus.circle")
            }
        }
        .displayName("Add payment")
        .description("Opens DayLedger to add a cash payment.")
    }
}

/// The widget extension's half of `OpenAddPaymentIntent`. The system runs that intent inside the
/// app (it opens the app), where App/Intents/AddPaymentIntent.swift does the navigating, so there
/// is nothing to do here.
@MainActor
enum AddPaymentRoute {
    static func open() {}
}
