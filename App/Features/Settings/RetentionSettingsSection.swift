import SwiftUI

/// Settings → Keep history: how long transactions and visits are kept, on this iPhone and in the
/// account. Shortening the period asks first and says how much will be deleted.
struct RetentionSettingsSection: View {
    let environment: AppEnvironment
    @Bindable var settings: AppSettings

    @State private var pending: DataRetention?
    @State private var pendingCounts = (transactions: 0, visits: 0)

    var body: some View {
        Section {
            Picker("Keep history", selection: Binding(get: { settings.dataRetention }, set: { choose($0) })) {
                ForEach(DataRetention.allCases) { retention in
                    Text(retention.title).tag(retention)
                }
            }
            .accessibilityIdentifier("dataRetention")
        } header: {
            Text("History")
        } footer: {
            Text(footer)
        }
        .confirmationDialog(confirmationTitle, isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible) {
            Button("Delete older history", role: .destructive) {
                if let pending { apply(pending) }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text(confirmationMessage)
        }
    }

    private var footer: String {
        var text = String(localized: "Older transactions and visits are deleted from this iPhone automatically.")
        if environment.account.isSignedIn {
            text += " " + String(localized: "The setting applies to all your devices, and the deleted history is removed from your DayLedger account too.")
        }
        text += " " + String(localized: "Events already in your calendar stay there.")
        return text
    }

    private var confirmationTitle: String {
        String(localized: "Keep \(pending?.title ?? "") of history?")
    }

    private var confirmationMessage: String {
        String(localized: "\(pendingCounts.transactions) transactions and \(pendingCounts.visits) visits are older than that. They'll be deleted from this iPhone and from your account, and can't be brought back.")
    }

    private func choose(_ retention: DataRetention) {
        guard retention != settings.dataRetention else { return }
        let counts = environment.retention.count(for: retention)
        if counts.transactions + counts.visits == 0 {
            // A longer period, or nothing old enough yet: nothing to confirm.
            apply(retention)
        } else {
            pendingCounts = counts
            pending = retention
        }
    }

    private func apply(_ retention: DataRetention) {
        settings.dataRetention = retention
        environment.retention.apply()
        Task { await environment.coordinator.request([.widget, .cloud]) }
    }
}
