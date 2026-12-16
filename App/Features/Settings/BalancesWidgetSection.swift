import SharedModels
import SwiftUI

/// Settings → Balances widget: the switch that lets the balances widget show the accounts'
/// balances. Off unless turned on, because balances on the Home Screen or Lock Screen can be seen
/// by anyone holding the iPhone.
struct BalancesWidgetSection: View {
    var body: some View {
        if let service = AccountBalanceService.current {
            Section {
                Toggle("Show balances in a widget", isOn: Binding(
                    get: { service.isWidgetEnabled },
                    set: { service.setWidgetEnabled($0) }
                ))
                .accessibilityIdentifier("balancesWidgetEnabled")
            } header: {
                Text("Balances widget")
            } footer: {
                Text("Lets the Balances widget list your accounts and cards on the Home Screen or Lock Screen. Edit the widget to hide amounts. Off by default.")
            }
        }
    }
}
