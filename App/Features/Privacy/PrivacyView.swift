import SwiftUI

struct PrivacyView: View {
    let eraser: DataEraser
    var onErased: () -> Void

    @State private var isConfirming = false
    @State private var isErasing = false
    @State private var resultMessage: String?
    @State private var resultTitle = String(localized: "Data deleted")
    @State private var deleteCalendars = true
    @State private var sharesUsageCounts = UsageCounts.current?.isEnabled ?? false

    var body: some View {
        List {
            Section("What DayLedger collects") {
                PrivacyRow(icon: "building.columns", title: String(localized: "Bank transactions"),
                           detail: String(localized: "Merchant, amount, time and category for accounts you connect. Read-only: DayLedger cannot move money."))
                PrivacyRow(icon: "location", title: String(localized: "Places you visit"),
                           detail: String(localized: "Only if you turn on location logging. Uses iOS visit detection (not continuous GPS) to record arrival and departure times, the visit's coordinates and a nearby place name."))
                PrivacyRow(icon: "calendar", title: String(localized: "Calendar"),
                           detail: String(localized: "Only if you turn on calendar writing. DayLedger writes to its own \"DayLedger\" calendar (Apple Calendar on this iPhone, or Google Calendar if you choose it) and reads only busy/free times from your other calendars, never their titles or details."))
                PrivacyRow(icon: "sparkles", title: String(localized: "AI suggestions (optional, DayLedger Pro)"),
                           detail: String(localized: "Only if you turn them on and ask for suggestions."))
                PrivacyRow(icon: "person.crop.circle", title: String(localized: "Your DayLedger account (optional)"),
                           detail: String(localized: "Only if you create one: your email address and your DayLedger Pro subscription status. Everything else in DayLedger works without an account."))
                PrivacyRow(icon: "chart.bar", title: String(localized: "Anonymous usage counts (optional)"),
                           detail: String(localized: "Only if you switch them on below: the day you first reached each of five steps in the app. Never anything about your money."))
            }

            Section("Where it goes") {
                PrivacyRow(icon: "iphone", title: String(localized: "On this device"),
                           detail: String(localized: "Transactions and visits are stored on your iPhone so DayLedger works offline. Sign-in tokens and API keys are kept in the iOS Keychain and never leave the device except to the service they belong to."))
                PrivacyRow(icon: "lock.icloud", title: String(localized: "Your DayLedger account (DayLedger Pro)"),
                           detail: String(localized: "If you sign in, transactions sync to your account so they survive a new iPhone. Visits sync only if you turn on visit sync. Both are end-to-end encrypted on your iPhone before upload, with a key kept in your iCloud Keychain (and, if you make one, unlockable with a recovery key only you have): DayLedger's servers store only ciphertext and can't read merchants, amounts, places or coordinates. Your preferences (such as which features are on) are synced unencrypted; budgets stay on this iPhone. Bank, Google and AI keys are never uploaded. Settings → Keep history deletes older transactions and visits here and in your account."))
                PrivacyRow(icon: "arrow.left.arrow.right", title: String(localized: "TrueLayer and your bank"),
                           detail: String(localized: "TrueLayer passes transactions from your bank straight to the app. Your bank password is entered on your bank's own page, never in DayLedger. When connecting or refreshing access, DayLedger's server adds the app's TrueLayer credentials to the request; it passes the access tokens through without storing or logging them."))
                PrivacyRow(icon: "calendar.badge.plus", title: String(localized: "Your calendar"),
                           detail: String(localized: "Visit entries (place, times, matching spend) are written to your DayLedger calendar: on this iPhone (and iCloud, if your calendars sync there) with Apple Calendar, or in your Google account with Google Calendar."))
                PrivacyRow(icon: "sparkles", title: String(localized: "AI provider"),
                           detail: String(localized: "When you ask for suggestions, an anonymised summary goes through DayLedger's server to Anthropic (Claude): place names with typical days and times, spending per category rounded to £5, and busy/free blocks. Never coordinates, addresses, account numbers, individual transactions or event titles. DayLedger stores neither the summary nor the answer, only how many requests you made today."))
                PrivacyRow(icon: "xmark.shield", title: String(localized: "No tracking"),
                           detail: String(localized: "DayLedger has no ads and no third-party analytics, and never sells your data. The only usage information it can send is the anonymous counts below, and only if you switch them on."))
            }

            Section {
                Toggle("Share anonymous usage counts", isOn: $sharesUsageCounts)
                    .accessibilityIdentifier("usageCountsToggle")
                    .onChange(of: sharesUsageCounts) { _, isOn in
                        Task { await UsageCounts.current?.setEnabled(isOn) }
                    }
            } footer: {
                Text("Off unless you switch it on. When on, DayLedger sends its own server the day you first reached each of five steps (opened the app, connected a bank, saw the DayLedger Pro screen, started a trial, subscribed), the app version and a random number made just for this. Steps you reached before switching it on are included. It isn't linked to your account, email or device, goes to no one else, and never includes amounts, merchants, categories, transactions, balances, places or anything you type. Switching it off stops this and deletes the counts already sent.")
            }

            Section {
                Toggle("Also delete the DayLedger calendar", isOn: $deleteCalendars)
                Button(role: .destructive) {
                    isConfirming = true
                } label: {
                    if isErasing {
                        ProgressView()
                    } else {
                        Label("Delete all my data", systemImage: "trash")
                    }
                }
                .disabled(isErasing)
                .accessibilityIdentifier("deleteAllData")
            } footer: {
                Text("Deletes your DayLedger account and everything synced to it (if you're signed in), stops location logging, disconnects your banks, signs out of Google, deletes every transaction and visit on this device, and clears all keys from the Keychain. An App Store subscription must be cancelled separately in Settings → Apple ID → Subscriptions. Data already held by your bank, Google or an AI provider is governed by their own policies.")
            }
        }
        .navigationTitle("Privacy & your data")
        .confirmationDialog("Delete all your DayLedger data?", isPresented: $isConfirming, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { erase() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert(resultTitle, isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK") { onErased() }
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func erase() {
        isErasing = true
        Task {
            let report = await eraser.eraseAll(deleteCalendars: deleteCalendars)
            isErasing = false
            if let reason = report.abortedReason {
                resultTitle = String(localized: "Nothing was deleted")
                resultMessage = reason
                return
            }
            // The erase switched usage counts off (and asked for the counts already sent to be deleted).
            sharesUsageCounts = false
            resultTitle = String(localized: "Data deleted")
            resultMessage = report.failures.isEmpty
                ? String(localized: "All DayLedger data has been removed from this device.")
                : String(localized: "Most data was removed, but some items failed:\n") + report.failures.joined(separator: "\n")
        }
    }
}

private struct PrivacyRow: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(.tint)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
