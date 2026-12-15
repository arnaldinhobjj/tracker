import SwiftUI

/// Settings → Lock: require Face ID (or the passcode) to open DayLedger, straight away or after
/// it has been in the background for a minute or five.
struct AppLockSettingsSection: View {
    let lock: AppLock

    @State private var message: LocalizedStringKey?

    var body: some View {
        Section {
            Toggle("Require Face ID", isOn: Binding(get: { lock.isEnabled }, set: { enabled in
                Task {
                    switch await lock.setEnabled(enabled) {
                    case .enabled, .disabled: message = nil
                    case .unavailable: message = "Set a passcode for this iPhone in the Settings app first."
                    case .notConfirmed: message = "The lock is still off: Face ID wasn't confirmed."
                    }
                }
            }))
            .accessibilityIdentifier("appLock")
            if lock.isEnabled {
                Picker("Require after", selection: Binding(get: { lock.requireAfter }, set: { lock.requireAfter = $0 })) {
                    ForEach(AppLockDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
                .accessibilityIdentifier("appLockRequireAfter")
            }
        } header: {
            Text("Lock")
        } footer: {
            Text(message ?? "Ask for Face ID, Touch ID or your passcode when DayLedger opens, and hide your spending in the app switcher. Widgets and Siri still show today's total.")
        }
    }
}
