import SwiftUI

/// Settings → Notifications: the daily and weekly spending summaries and budget alerts.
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
            Toggle("Weekly summary", isOn: Binding(get: { settings.weeklySummaryEnabled }, set: { enabled in
                Task {
                    let isOn = await environment.weeklySummary.setEnabled(enabled)
                    wasRefused = enabled && !isOn
                }
            }))
            .accessibilityIdentifier("weeklySummary")
            Toggle("Budget alerts", isOn: Binding(get: { settings.budgetAlertsEnabled }, set: { enabled in
                Task {
                    let isOn = await environment.budgetAlerts.setEnabled(enabled)
                    wasRefused = enabled && !isOn
                }
            }))
            .accessibilityIdentifier("budgetAlerts")
        } header: {
            Text("Notifications")
        } footer: {
            if wasRefused {
                Text("Notifications are off for DayLedger. Turn them on in the Settings app → DayLedger → Notifications.")
            } else {
                Text("The daily summary says what you've spent, from DayLedger's latest bank update. The weekly summary comes on Sunday evening and compares the week with the one before. Budget alerts tell you when a category reaches 80% of its monthly budget, and if it goes over (set budgets in Insights).")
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
