import AuthenticationServices
import BankKit
import Observation
import SharedModels
import SwiftUI

/// Settings section listing linked banks, with connect / reconnect / disconnect.
struct BankConnectionsSection: View {
    @Bindable var model: BankConnectionViewModel
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    var body: some View {
        Section {
            if !model.isConfigured {
                Label("Add your TrueLayer client ID to Config/Local.xcconfig to connect a bank.", systemImage: "wrench.and.screwdriver")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(model.connections) { connection in
                let daysLeft = model.daysLeft(for: connection)
                let expiresSoon = daysLeft.map(BankAccessCountdown.isSoon(daysLeft:)) ?? false
                HStack {
                    VStack(alignment: .leading) {
                        Text(connection.providerName)
                        Text(connection.needsReconnect ? "Access expired, reconnect" : "Connected \(connection.connectedAt.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(connection.needsReconnect ? .orange : .secondary)
                        if let daysLeft {
                            Text(BankAccessCountdown.text(daysLeft: daysLeft))
                                .font(.caption)
                                .foregroundStyle(expiresSoon ? Design.Palette.warning : Design.Palette.textSecondary)
                                .accessibilityIdentifier("bankAccessCountdown")
                        }
                    }
                    Spacer()
                    if connection.needsReconnect || expiresSoon {
                        Button("Reconnect") { connect() }
                            .buttonStyle(.bordered)
                    }
                }
                .swipeActions {
                    Button("Disconnect", role: .destructive) {
                        Task { await model.disconnect(connection) }
                    }
                }
                if let scope = AccountScopeStore.current {
                    ForEach(AccountScopeStore.accounts(of: connection.id)) { account in
                        Toggle(isOn: Binding(get: { scope.counts(accountID: account.accountID) },
                                             set: { scope.setCounts($0, accountID: account.accountID) })) {
                            VStack(alignment: .leading) {
                                Text(account.name)
                                Text("Count in spending")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("accountCountsInSpending")
                    }
                }
            }
            if model.canWarnBeforeExpiry, !model.connections.isEmpty {
                Toggle("Warn me a week before access expires", isOn: Binding(
                    get: { model.warnsBeforeExpiry },
                    set: { on in Task { await model.setWarnsBeforeExpiry(on) } }
                ))
                .accessibilityIdentifier("bankExpiryWarningToggle")
            }
            Button {
                connect()
            } label: {
                if model.isConnecting {
                    ProgressView()
                } else {
                    Label(model.connections.isEmpty ? "Connect a bank" : "Connect another bank", systemImage: "plus.circle")
                }
            }
            .disabled(!model.isConfigured || model.isConnecting)
        } header: {
            Text("Bank accounts")
        } footer: {
            VStack(alignment: .leading, spacing: Design.Spacing.xs) {
                if AccountScopeStore.current != nil, !model.connections.isEmpty {
                    Text("Turn off Count in spending for an account you don't want in totals, budgets, widgets or AI, like a joint or business account. Its payments stay in your history and its balance on the Balances card.")
                }
                Text("DayLedger uses TrueLayer, an FCA-authorised Open Banking provider, for read-only access. Your bank login details never pass through the app. Banks ask you to confirm access again every \(BankConnection.accessDays) days.")
            }
        }
    }

    private func connect() {
        Task { await model.connect(using: webAuthenticationSession) }
    }
}

/// Which accounts count in spending (`AccountScope`), for the switches above. The transaction
/// repository reads it on every list read, so a change shows everywhere at the next redraw.
@MainActor
@Observable
final class AccountScopeStore {
    /// The running app's instance (set by `start(in:)`).
    static var current: AccountScopeStore?

    private(set) var scope: AccountScope

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let onChange: @MainActor () -> Void

    init(defaults: UserDefaults, onChange: @escaping @MainActor () -> Void = {}) {
        self.defaults = defaults
        self.onChange = onChange
        scope = AccountScope.read(from: defaults)
    }

    /// Creates the running app's instance and has the transaction repository apply it.
    static func start(in environment: AppEnvironment) {
        let defaults = environment.defaults
        let publisher = environment.widgetPublisher
        current = AccountScopeStore(defaults: defaults) { _ = publisher.publish() }
        // Read from the defaults each time, so "Delete all my data" puts every account back.
        environment.transactionRepository.accountScope = { AccountScope.read(from: defaults) }
    }

    func counts(accountID: String) -> Bool {
        _ = scope // Redraws the switch after a change.
        return AccountScope.read(from: defaults).counts(accountID: accountID)
    }

    func setCounts(_ counts: Bool, accountID: String) {
        var updated = AccountScope.read(from: defaults)
        updated.setCounts(counts, accountID: accountID)
        updated.write(to: defaults)
        scope = updated
        // The widgets show the new totals now.
        onChange()
    }

    /// The accounts of a bank connection, as the Balances card knows them.
    static func accounts(of connectionID: String) -> [AccountBalance] {
        (AccountBalanceService.current?.summary.balances ?? []).filter { $0.connectionID == connectionID }
    }
}
