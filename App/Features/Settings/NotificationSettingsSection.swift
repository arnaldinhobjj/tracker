import SwiftUI

/// Settings → Notifications: the daily spending summary.
struct NotificationSettingsSection: View {
    let environment: AppEnvironment
    @Bindable var settings: AppSettings

    @State private var wasRefused = false

    var body: some View {
        Section {
            Toggle("Daily summary", isOn: Binding(get: { settings.dailySummaryEnabled }, set: { enabled in
                Task {
                    let isOn = await environment.dailySummary.setEnabled(enabled)
                    wasRefused = enabled && !isOn
                }
            }))
            .accessibilityIdentifier("dailySummary")
            if settings.dailySummaryEnabled {
                DatePicker("Time", selection: Binding(get: { time }, set: { setTime($0) }), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("Notifications")
        } footer: {
            if wasRefused {
                Text("Notifications are off for DayLedger. Turn them on in the Settings app → DayLedger → Notifications.")
            } else {
                Text("A notification each day with what you've spent, from DayLedger's latest bank update.")
            }
        }
    }

    private var time: Date {
        Calendar.current.date(byAdding: .minute, value: settings.dailySummaryMinutes, to: Calendar.current.startOfDay(for: Date())) ?? Date()
    }

    private func setTime(_ date: Date) {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        settings.dailySummaryMinutes = (components.hour ?? 20) * 60 + (components.minute ?? 0)
        Task { await environment.dailySummary.update() }
    }
}
