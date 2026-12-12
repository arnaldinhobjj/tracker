import AuthenticationServices
import BankKit
import Foundation
import Observation
import SwiftUI

/// Drives the "Connect a bank" flow through TrueLayer's hosted bank picker.
@MainActor
@Observable
final class BankConnectionViewModel {
    private(set) var connections: [BankConnection] = []
    private(set) var isConnecting = false
    var error: UserFacingError?
    /// Whether the "a week before access expires" warning will arrive (its switch in the bank list).
    private(set) var warnsBeforeExpiry = false

    private let bank: BankService
    private let sync: TransactionSyncService
    private let expiryReminder: BankExpiryReminderService?
    private let now: () -> Date

    init(bank: BankService, sync: TransactionSyncService, expiryReminder: BankExpiryReminderService? = .current,
         now: @escaping () -> Date = Date.init) {
        self.bank = bank
        self.sync = sync
        self.expiryReminder = expiryReminder
        self.now = now
        reload()
    }

    var isConfigured: Bool { bank.isConfigured }

    /// False where there is no reminder service to switch (previews).
    var canWarnBeforeExpiry: Bool { expiryReminder != nil }

    func reload() {
        connections = bank.connections()
        // A bank connected, reconnected or removed changes which warnings are wanted.
        Task { await refreshExpiryWarning() }
    }

    /// Brings the scheduled warnings, and the switch, in step with the connected banks.
    func refreshExpiryWarning() async {
        guard let expiryReminder else { return }
        await expiryReminder.update()
        warnsBeforeExpiry = await expiryReminder.isOn()
    }

    /// The switch in the bank list. Turning it on asks for notification permission if needed.
    func setWarnsBeforeExpiry(_ on: Bool) async {
        guard let expiryReminder else { return }
        warnsBeforeExpiry = on
        warnsBeforeExpiry = await expiryReminder.setEnabled(on)
    }

    /// Days until access to `connection` is expected to run out; nil when there's no countdown to show.
    func daysLeft(for connection: BankConnection) -> Int? {
        BankAccessCountdown.daysLeft(for: connection, now: now())
    }

    func connect(using session: WebAuthenticationSession) async {
        guard !isConnecting else { return }
        // The sample bank has no login: connecting a real one starts by leaving sample data.
        if SampleDataMode.leaveIfActive() { return }
        isConnecting = true
        defer { isConnecting = false }
        do {
            let request = try bank.makeAuthorizationRequest()
            let callbackURL = try await session.authenticate(
                using: request.url,
                callbackURLScheme: request.callbackURLScheme,
                preferredBrowserSession: .ephemeral
            )
            _ = try await bank.completeAuthorization(callbackURL: callbackURL, request: request)
            error = nil
            reload()
            _ = await sync.sync()
        } catch let authError as ASWebAuthenticationSessionError where authError.code == .canceledLogin {
            // User closed the sheet; nothing to report.
        } catch {
            self.error = UserFacingError(error)
        }
        reload()
    }

    func disconnect(_ connection: BankConnection) async {
        // Disconnecting the sample bank removes the sample data with it.
        if SampleDataMode.leaveIfActive() { return }
        await bank.disconnect(connectionID: connection.id)
        reload()
    }
}
