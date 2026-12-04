import AIKit
import AccountKit
import CalendarKit
import Foundation
import Observation
import SharedModels

/// User preferences. Stored in the App Group defaults so extensions can read them.
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var locationLoggingEnabled: Bool {
        didSet {
            defaults.set(locationLoggingEnabled, forKey: Keys.location)
            touch()
        }
    }
    var calendarWritingEnabled: Bool {
        didSet {
            defaults.set(calendarWritingEnabled, forKey: Keys.calendar)
            touch()
        }
    }
    /// Only log businesses and landmarks, not street addresses (keeps home and friends' houses out).
    var onlyNamedPlaces: Bool {
        didSet {
            defaults.set(onlyNamedPlaces, forKey: Keys.namedOnly)
            touch()
        }
    }
    /// Shorter stays aren't written to the calendar.
    var minimumVisitMinutes: Int {
        didSet {
            defaults.set(minimumVisitMinutes, forKey: Keys.minimumMinutes)
            touch()
        }
    }

    /// Opt-in AI assistant. Off until the user connects a provider.
    var aiAssistantEnabled: Bool {
        didSet {
            defaults.set(aiAssistantEnabled, forKey: Keys.ai)
            touch()
        }
    }

    /// Which calendar visits and suggestions are written to. Kept on this device only (not synced):
    /// it depends on this iPhone's calendar permission or Google sign-in.
    var calendarDestination: CalendarDestinationKind {
        didSet { defaults.set(calendarDestination.rawValue, forKey: Keys.calendarDestination) }
    }

    /// How long transactions and visits are kept, here and in the account. Account-wide (synced).
    var dataRetention: DataRetention {
        didSet {
            defaults.set(dataRetention.rawValue, forKey: Keys.retention)
            touch()
        }
    }

    /// Monthly spending limits per category, in minor units. Kept on this iPhone only for now:
    /// account settings are stored unencrypted, and budgets say a lot about someone's finances.
    var categoryBudgets: [SpendCategory: Int] {
        didSet { defaults.set(BudgetCalculator.encode(categoryBudgets), forKey: Keys.budgets) }
    }

    /// The latest monthly review written by DayLedger AI, so it's written once per month. Kept on
    /// this iPhone, like the budgets.
    var aiMonthlyReview: MonthlyReview? {
        didSet { defaults.set(aiMonthlyReview.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.aiMonthlyReview) }
    }

    /// Merchants always put in a category (`MerchantCategoryRules`). Kept on this iPhone.
    var merchantCategoryRules: [MerchantCategoryRule] {
        didSet { defaults.set(try? JSONEncoder().encode(merchantCategoryRules), forKey: Keys.merchantRules) }
    }

    /// Ask for Face ID (or the passcode) to open DayLedger. Kept on this iPhone.
    var appLockEnabled: Bool {
        didSet { defaults.set(appLockEnabled, forKey: Keys.appLock) }
    }

    /// A notification when a category reaches 80% of its budget, and when it goes over. Kept on
    /// this iPhone, like the budgets.
    var budgetAlertsEnabled: Bool {
        didSet { defaults.set(budgetAlertsEnabled, forKey: Keys.budgetAlerts) }
    }
    /// Budget alerts already sent (`BudgetAlertPlanner.key`), so each is sent once a month.
    var budgetAlertsSent: Set<String> {
        didSet { defaults.set(budgetAlertsSent.sorted(), forKey: Keys.budgetAlertsSent) }
    }

    /// A notification each evening with what was spent that day. Kept on this iPhone (it needs this
    /// iPhone's notification permission).
    var dailySummaryEnabled: Bool {
        didSet { defaults.set(dailySummaryEnabled, forKey: Keys.dailySummary) }
    }
    /// When the daily summary is shown, in minutes after midnight (20:00 by default).
    var dailySummaryMinutes: Int {
        didSet { defaults.set(dailySummaryMinutes, forKey: Keys.dailySummaryMinutes) }
    }

    /// Regular payments the user hid (`RecurringPayment.id`): not regular, or cancelled.
    var hiddenRegularPayments: Set<String> {
        didSet { defaults.set(hiddenRegularPayments.sorted(), forKey: Keys.hiddenRegularPayments) }
    }
    /// Regular payments to be reminded about the day before they're due.
    var renewalReminders: Set<String> {
        didSet { defaults.set(renewalReminders.sorted(), forKey: Keys.renewalReminders) }
    }

    /// A notification for each payment of at least `largePaymentThresholdMinor`. Kept on this
    /// iPhone (it needs this iPhone's notification permission).
    var largePaymentAlertsEnabled: Bool {
        didSet { defaults.set(largePaymentAlertsEnabled, forKey: Keys.largePayments) }
    }
    /// £100 by default.
    var largePaymentThresholdMinor: Int {
        didSet { defaults.set(largePaymentThresholdMinor, forKey: Keys.largePaymentThreshold) }
    }
    /// Payments already alerted (`LargePaymentAlertService.key`), so each is sent once.
    var largePaymentAlertsSent: Set<String> {
        didSet { defaults.set(largePaymentAlertsSent.sorted(), forKey: Keys.largePaymentsSent) }
    }

    /// A notification on Sunday evenings comparing the week's spending with the week before. Kept
    /// on this iPhone, like the daily summary.
    var weeklySummaryEnabled: Bool {
        didSet { defaults.set(weeklySummaryEnabled, forKey: Keys.weeklySummary) }
    }

    /// Upload visits (end-to-end encrypted) to the DayLedger account. Account-wide (synced like
    /// the settings above), and off until the user turns it on: visits are where you've been.
    var visitSyncEnabled: Bool {
        didSet {
            defaults.set(visitSyncEnabled, forKey: Keys.visitSync)
            touch()
        }
    }

    private enum Keys {
        static let visitSync = "settings.visitSync"
        static let budgets = "settings.categoryBudgets"
        static let appLock = "settings.appLock"
        static let aiMonthlyReview = "settings.aiMonthlyReview"
        static let merchantRules = "settings.merchantCategoryRules"
        static let budgetAlerts = "settings.budgetAlerts"
        static let budgetAlertsSent = "settings.budgetAlertsSent"
        static let dailySummary = "settings.dailySummary"
        static let dailySummaryMinutes = "settings.dailySummaryMinutes"
        static let weeklySummary = "settings.weeklySummary"
        static let largePayments = "settings.largePayments"
        static let hiddenRegularPayments = "settings.hiddenRegularPayments"
        static let renewalReminders = "settings.renewalReminders"
        static let largePaymentThreshold = "settings.largePaymentThreshold"
        static let largePaymentsSent = "settings.largePaymentsSent"
        static let retention = "settings.dataRetention"
        static let calendarDestination = "settings.calendarDestination"
        static let ai = "settings.aiAssistant"
        static let location = "settings.locationLogging"
        static let calendar = "settings.calendarWriting"
        static let namedOnly = "settings.onlyNamedPlaces"
        static let minimumMinutes = "settings.minimumVisitMinutes"
        static let changedAt = "settings.changedAt"
    }

    /// True while settings pulled from the cloud are applied, so they don't count as local edits.
    @ObservationIgnored private var isApplyingRemote = false

    /// When the user last changed a setting on this device (for cloud sync, last write wins).
    var changedAt: Date? {
        defaults.object(forKey: Keys.changedAt) as? Date
    }

    private func touch() {
        guard !isApplyingRemote else { return }
        defaults.set(Date(), forKey: Keys.changedAt)
    }

    /// The settings as stored in `user_settings.settings`.
    var synced: SyncedSettings {
        SyncedSettings(locationLogging: locationLoggingEnabled, calendarWriting: calendarWritingEnabled,
                       onlyNamedPlaces: onlyNamedPlaces, minimumVisitMinutes: minimumVisitMinutes, aiAssistant: aiAssistantEnabled,
                       visitSync: visitSyncEnabled, retentionDays: dataRetention.days)
    }

    /// Applies settings from another device. Location logging is deliberately not applied: it
    /// needs this iPhone's own permission and consent, so it is only ever turned on here.
    func applyRemote(_ remote: SyncedSettings) {
        isApplyingRemote = true
        defer { isApplyingRemote = false }
        if calendarWritingEnabled != remote.calendarWriting { calendarWritingEnabled = remote.calendarWriting }
        if onlyNamedPlaces != remote.onlyNamedPlaces { onlyNamedPlaces = remote.onlyNamedPlaces }
        if minimumVisitMinutes != remote.minimumVisitMinutes { minimumVisitMinutes = max(1, remote.minimumVisitMinutes) }
        if aiAssistantEnabled != remote.aiAssistant { aiAssistantEnabled = remote.aiAssistant }
        if visitSyncEnabled != remote.visitSync { visitSyncEnabled = remote.visitSync }
        let retention = DataRetention(days: remote.retentionDays)
        if dataRetention != retention { dataRetention = retention }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        // Everything that leaves the device or tracks you is off until you turn it on.
        locationLoggingEnabled = defaults.object(forKey: Keys.location) as? Bool ?? false
        let calendarWriting = defaults.object(forKey: Keys.calendar) as? Bool ?? false
        calendarWritingEnabled = calendarWriting
        onlyNamedPlaces = defaults.object(forKey: Keys.namedOnly) as? Bool ?? true
        minimumVisitMinutes = defaults.object(forKey: Keys.minimumMinutes) as? Int ?? 5
        aiAssistantEnabled = defaults.object(forKey: Keys.ai) as? Bool ?? false
        visitSyncEnabled = defaults.object(forKey: Keys.visitSync) as? Bool ?? false
        dailySummaryEnabled = defaults.object(forKey: Keys.dailySummary) as? Bool ?? false
        dailySummaryMinutes = defaults.object(forKey: Keys.dailySummaryMinutes) as? Int ?? 20 * 60
        weeklySummaryEnabled = defaults.object(forKey: Keys.weeklySummary) as? Bool ?? false
        largePaymentAlertsEnabled = defaults.object(forKey: Keys.largePayments) as? Bool ?? false
        largePaymentThresholdMinor = defaults.object(forKey: Keys.largePaymentThreshold) as? Int ?? 10_000
        largePaymentAlertsSent = Set(defaults.stringArray(forKey: Keys.largePaymentsSent) ?? [])
        hiddenRegularPayments = Set(defaults.stringArray(forKey: Keys.hiddenRegularPayments) ?? [])
        renewalReminders = Set(defaults.stringArray(forKey: Keys.renewalReminders) ?? [])
        budgetAlertsEnabled = defaults.object(forKey: Keys.budgetAlerts) as? Bool ?? false
        appLockEnabled = defaults.object(forKey: Keys.appLock) as? Bool ?? false
        budgetAlertsSent = Set(defaults.stringArray(forKey: Keys.budgetAlertsSent) ?? [])
        categoryBudgets = BudgetCalculator.decode(defaults.dictionary(forKey: Keys.budgets) as? [String: Int] ?? [:])
        merchantCategoryRules = defaults.data(forKey: Keys.merchantRules)
            .flatMap { try? JSONDecoder().decode([MerchantCategoryRule].self, from: $0) } ?? []
        aiMonthlyReview = defaults.data(forKey: Keys.aiMonthlyReview).flatMap { try? JSONDecoder().decode(MonthlyReview.self, from: $0) }
        dataRetention = defaults.string(forKey: Keys.retention).flatMap(DataRetention.init(rawValue:)) ?? .forever
        if let raw = defaults.string(forKey: Keys.calendarDestination), let kind = CalendarDestinationKind(rawValue: raw) {
            calendarDestination = kind
        } else {
            // Apple Calendar for new users. Anyone already writing to Google (before Apple Calendar
            // existed) stays on Google; the choice is saved so it never changes by itself.
            let kind: CalendarDestinationKind = calendarWriting ? .google : .apple
            calendarDestination = kind
            defaults.set(kind.rawValue, forKey: Keys.calendarDestination)
        }
    }

    func resetToDefaults() {
        locationLoggingEnabled = false
        calendarWritingEnabled = false
        onlyNamedPlaces = true
        minimumVisitMinutes = 5
        aiAssistantEnabled = false
        visitSyncEnabled = false
        dataRetention = .forever
        categoryBudgets = [:]
        aiMonthlyReview = nil
        merchantCategoryRules = []
        dailySummaryEnabled = false
        dailySummaryMinutes = 20 * 60
        weeklySummaryEnabled = false
        largePaymentAlertsEnabled = false
        largePaymentThresholdMinor = 10_000
        largePaymentAlertsSent = []
        hiddenRegularPayments = []
        renewalReminders = []
        budgetAlertsEnabled = false
        budgetAlertsSent = []
        appLockEnabled = false
        calendarDestination = .apple
    }
}
