import Foundation
import SecureStore
import SharedModels

/// Implements "Delete all my data": revokes remote access where possible and wipes
/// everything stored on this device.
@MainActor
struct DataEraser {
    let environment: AppEnvironment

    struct Report {
        var failures: [String] = []
        /// The DayLedger account (and its cloud copy) was deleted.
        var deletedAccount = false
        /// Nothing was erased because the cloud account couldn't be deleted first.
        var abortedReason: String?
    }

    /// Erases everything. When signed in to a DayLedger account, the account and its cloud copy
    /// are deleted first (if that fails nothing else is touched, so it can be retried), and the
    /// user is signed out at the end.
    func eraseAll(deleteCalendars: Bool) async -> Report {
        var report = Report()
        let account = environment.account

        // Cloud account first: it needs the session that step 3 removes from the Keychain.
        let hasCloudAccount = account.isSignedIn && !account.isDeveloperAccount
        if hasCloudAccount {
            guard let rest = environment.cloudREST else {
                report.abortedReason = String(localized: "Your DayLedger account can't be reached from this build, so nothing was deleted.")
                return report
            }
            do {
                try await rest.deleteAccount()
                report.deletedAccount = true
            } catch {
                report.abortedReason = String(localized: "Couldn't delete your DayLedger account (\(UserFacingError(error).message)) Nothing was deleted; please try again.")
                return report
            }
        }

        // 0. Stop collecting before deleting.
        environment.locationLogging.setEnabled(false)
        environment.settings.calendarWritingEnabled = false

        // Optionally remove the DayLedger calendar (Apple and/or Google), then revoke Google.
        if deleteCalendars {
            report.failures += await environment.calendarSync.deleteCalendars()
        }
        await environment.googleAuth.signOut()
        environment.calendarSync.forgetCalendar()

        // 1. Revoke bank consent with TrueLayer and forget the connections.
        await environment.bankService.disconnectAll()
        // Their expiry warnings go too, while the list of what is scheduled is still there.
        BankExpiryReminderService.current?.cancelAll()

        // 2. Local database (transactions and everything else cached).
        do {
            try environment.transactionRepository.deleteAll()
            try environment.visitRepository.deleteAll()
            try environment.cloudSync.goals.deleteAll()
        } catch {
            report.failures.append(String(localized: "Local database: \(error.localizedDescription)"))
        }

        // 3. Every Keychain item (bank tokens, Google tokens, AI API keys, the account session).
        do {
            try environment.secureStore.removeAll()
        } catch {
            report.failures.append(String(localized: "Keychain: \(error.localizedDescription)"))
        }

        // 4. The widgets' copies of today's spending and the payday forecast.
        environment.widgetPublisher.clear()
        PaydayForecastService.current?.clear()
        ReceiptStore.current?.deleteAll()

        // 5. Preferences and sync bookkeeping.
        //    Usage counts go off with them; what was already sent still has to be deleted.
        environment.transactionSync.reset()
        let usageDeletions = UsageCounts.deletionsOwed(in: environment.defaults)
        for key in environment.defaults.dictionaryRepresentation().keys {
            environment.defaults.removeObject(forKey: key)
        }
        UsageCounts.keepDeletionsOwed(usageDeletions, in: environment.defaults)
        Self.forgetCustomCategories()
        MerchantRenameStore.current?.reload()
        environment.renewalReminders.cancelAll()
        environment.settings.resetToDefaults()
        // The summaries are now off: remove the ones already scheduled.
        await environment.dailySummary.update()
        await environment.weeklySummary.update()
        await environment.renewalReminders.update()

        // 6. The account no longer exists: forget it on this device, including its end-to-end
        //    sync key (removed from iCloud Keychain, so from the user's other devices too).
        if hasCloudAccount {
            do {
                try environment.syncKeyStore.removeAll()
            } catch {
                report.failures.append(String(localized: "Sync key: \(error.localizedDescription)"))
            }
            environment.subscriptions.reset()
            await account.signOut()
        }
        // Ask for the usage counts to be deleted now; if that fails it is retried later.
        await UsageCounts.current?.flush()
        return report
    }

    // MARK: Switching accounts

    /// Key in `UserDefaults` holding the id of the last DayLedger account signed in on this device.
    static let lastAccountKey = "account.lastSignedInUserID"

    /// Called after a sign-in. When a *different* account was signed in on this device before,
    /// everything the previous person left here is wiped (bank and Google connections, cached
    /// transactions, visits and savings goals, AI keys, widget, preferences) so none of it is shown to, or
    /// uploaded into, the new account. Their cloud copy is untouched. The new session is kept.
    /// Returns true when data was wiped.
    @discardableResult
    func wipeIfDifferentAccount(newUserID: UUID) async -> Bool {
        let defaults = environment.defaults
        let previous = defaults.string(forKey: Self.lastAccountKey).flatMap(UUID.init(uuidString:))
        defer { defaults.set(newUserID.uuidString, forKey: Self.lastAccountKey) }
        guard let previous, previous != newUserID else { return false }

        environment.locationLogging.setEnabled(false)
        environment.settings.calendarWritingEnabled = false
        await environment.googleAuth.signOut()
        environment.calendarSync.forgetCalendar()
        await environment.bankService.disconnectAll()
        BankExpiryReminderService.current?.cancelAll()
        try? environment.transactionRepository.deleteAll()
        try? environment.visitRepository.deleteAll()
        // Savings goals too: left here they would be uploaded into the new account.
        try? environment.cloudSync.goals.deleteAll()
        ReceiptStore.current?.deleteAll()

        // Every Keychain item except the new account's session.
        let store = environment.secureStore
        let session = try? store.data(for: SecureStoreKey.supabaseSession)
        try? store.removeAll()
        if let session { try? store.set(session, for: SecureStoreKey.supabaseSession) }

        environment.widgetPublisher.clear()
        environment.transactionSync.reset()
        // The previous person's usage counts (if they had them on) are deleted, not inherited.
        let usageDeletions = UsageCounts.deletionsOwed(in: defaults)
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
        UsageCounts.keepDeletionsOwed(usageDeletions, in: defaults)
        Self.forgetCustomCategories()
        MerchantRenameStore.current?.reload()
        environment.renewalReminders.cancelAll()
        environment.settings.resetToDefaults()
        // The summaries are now off: remove the ones already scheduled.
        await environment.dailySummary.update()
        await environment.weeklySummary.update()
        await environment.renewalReminders.update()
        await UsageCounts.current?.flush()
        return true
    }

    /// The user's own categories were in the defaults just emptied: drop the copy in memory too,
    /// so pickers, budgets and the widgets stop showing them now rather than after a relaunch.
    /// Before `settings.resetToDefaults()`, which reads budgets against the list.
    private static func forgetCustomCategories() {
        CustomCategories.reloaded()
        NotificationCenter.default.post(name: CustomCategories.didChangeNotification, object: nil)
    }
}
