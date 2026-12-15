import BankKit
import Foundation
import Networking
import SwiftUI

/// "Updated 5 min ago": how fresh Today's payments are, from the last bank update that worked.
enum SyncFreshness {
    /// Under this, "Updated just now".
    static let justNow: TimeInterval = 60

    static func text(lastUpdate: Date, now: Date, locale: Locale = .current) -> String {
        let age = now.timeIntervalSince(lastUpdate)
        // A clock that moved back a little counts as just now too.
        guard age >= justNow else { return String(localized: "Updated just now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .numeric
        let relative = formatter.localizedString(for: lastUpdate, relativeTo: now)
        return String(localized: "Updated \(relative)")
    }
}

/// Why the last bank update didn't work, in plain words, and what the banner on Today offers.
struct SyncProblem: Equatable {
    enum Fix: Equatable {
        /// "Try again": the problem is likely to pass.
        case retry
        /// "Reconnect": the bank's access has ended, and only the user can renew it.
        case reconnect
    }

    let title: String
    let message: String
    let fix: Fix

    /// The banner for an update's outcome, or nil when it worked. With several banks failing, the
    /// one that needs reconnecting comes first, as nothing else fixes it.
    static func make(failures: [BankConnectionFailure], storageError: Error?, now: Date,
                     calendar: Calendar = .current) -> SyncProblem? {
        let problems = failures.map { make(for: $0, now: now, calendar: calendar) }
        if let reconnect = problems.first(where: { $0.fix == .reconnect }) { return reconnect }
        if let first = problems.first { return first }
        if storageError != nil {
            return SyncProblem(title: String(localized: "Couldn't save new payments"),
                               message: String(localized: "The bank sent them, but they couldn't be saved on this iPhone. Try again."),
                               fix: .retry)
        }
        return nil
    }

    static func make(for failure: BankConnectionFailure, now: Date, calendar: Calendar = .current) -> SyncProblem {
        let bank = failure.connection.providerName
        if accessEnded(failure, now: now, calendar: calendar) {
            return SyncProblem(
                title: String(localized: "Reconnect \(bank)"),
                message: String(localized: "DayLedger's access to \(bank) has ended. UK banks ask you to confirm it every 90 days. New payments won't come in until you reconnect."),
                fix: .reconnect)
        }
        switch failure.error {
        case .network(.offline):
            return SyncProblem(title: String(localized: "You're offline"),
                               message: String(localized: "Today shows payments from the last update. Try again when you're back online."),
                               fix: .retry)
        case .network(.timedOut), .network(.transport), .network(.cancelled):
            return SyncProblem(title: String(localized: "Couldn't reach \(bank)"),
                               message: String(localized: "The connection dropped or took too long. Check your signal and try again."),
                               fix: .retry)
        case .rateLimited:
            return SyncProblem(title: String(localized: "\(bank) is busy"),
                               message: String(localized: "The bank is limiting how often DayLedger can ask. Try again in a few minutes."),
                               fix: .retry)
        default:
            return SyncProblem(title: String(localized: "\(bank) had a problem"),
                               message: String(localized: "The bank's service didn't answer properly. This usually passes quickly, so try again soon."),
                               fix: .retry)
        }
    }

    /// Whether the bank said access has gone, or it failed after the 90 days DayLedger expects
    /// access to last (the same estimate as the expiry warning and the countdown in Settings).
    static func accessEnded(_ failure: BankConnectionFailure, now: Date, calendar: Calendar = .current) -> Bool {
        switch failure.error {
        case .reconnectRequired, .authorizationDenied, .notConnected, .network(.unauthorized), .network(.forbidden):
            return true
        default:
            return failure.connection.needsReconnect || failure.connection.daysUntilAccessExpires(now: now, calendar: calendar) < 0
        }
    }
}

/// Lets a UI test make Today's bank update fail (only together with the mock bank).
enum SyncStatusUITest {
    /// The update fails as if offline, until "Try again" is tapped.
    static let failureArgument = "-UITestBankUpdateFails"
    /// The bank's access has ended: every update fails until the bank is reconnected.
    static let accessEndedArgument = "-UITestBankAccessEnded"

    static func simulatedFailure(arguments: [String] = ProcessInfo.processInfo.arguments) -> BankError? {
        guard arguments.contains("-UITestMockData") else { return nil }
        if arguments.contains(accessEndedArgument) { return .reconnectRequired(connectionName: nil) }
        if arguments.contains(failureArgument) { return .network(.offline) }
        return nil
    }
}

/// The line under Today's hero card. Keeps itself current while the screen is open.
struct SyncFreshnessLine: View {
    let lastUpdate: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Label(SyncFreshness.text(lastUpdate: lastUpdate, now: context.date), systemImage: "arrow.clockwise")
                .labelStyle(.titleAndIcon)
                .font(.caption)
                .foregroundStyle(Design.Palette.textSecondary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(SyncFreshness.text(lastUpdate: lastUpdate, now: context.date))
                .accessibilityIdentifier("todaySyncStatus")
        }
    }
}

/// After a failed bank update: what went wrong, with "Try again" or "Reconnect".
struct SyncProblemBanner: View {
    let problem: SyncProblem
    let isRefreshing: Bool
    var retry: () -> Void
    var reconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Design.Spacing.xs) {
            Label(problem.title, systemImage: problem.fix == .reconnect ? "link.badge.plus" : "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Design.Tone.warning.color)
            Text(problem.message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            switch problem.fix {
            case .retry:
                Button(action: retry) {
                    if isRefreshing {
                        ProgressView()
                    } else {
                        Text("Try again")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isRefreshing)
                .accessibilityIdentifier("todaySyncRetry")
            case .reconnect:
                Button("Reconnect", action: reconnect)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("todaySyncReconnect")
            }
        }
        .padding(.vertical, Design.Spacing.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("todaySyncProblem")
    }
}
