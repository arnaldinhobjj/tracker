import Foundation
import SharedModels

/// Settings → Notifications → Price rises and new regular payments. After each bank sync, one
/// notification when a regular payment's latest charge is more than it used to be, and one when a
/// new regular payment is found. Each opens that payment's page. Off until switched on; worked
/// out on this iPhone, nothing is sent anywhere, and never for sample data. Payments hidden from
/// Regular payments are left out, and merchants show under the user's own names.
@MainActor
final class SubscriptionChangeAlertService {
    nonisolated static let notificationPrefix = "app.dayledger.regular-change."
    static let historyDays = 400

    /// The running app's instance (set by `start(in:)`), for the switch in Settings.
    static var current: SubscriptionChangeAlertService?

    let settings: SubscriptionChangeAlertSettings
    private let payments: (_ now: Date) -> [RecurringPayment]
    private let hidden: () -> Set<String>
    private let displayName: (String) -> String
    private let scheduler: NotificationScheduling
    private let now: () -> Date
    private let isSampleData: Bool

    init(payments: @escaping (_ now: Date) -> [RecurringPayment], hidden: @escaping () -> Set<String>,
         displayName: @escaping (String) -> String = { $0 }, scheduler: NotificationScheduling, defaults: UserDefaults,
         isSampleData: Bool, now: @escaping () -> Date = Date.init) {
        settings = SubscriptionChangeAlertSettings(defaults: defaults)
        self.payments = payments
        self.hidden = hidden
        self.displayName = displayName
        self.scheduler = scheduler
        self.now = now
        self.isSampleData = isSampleData
    }

    /// Creates the running app's instance and has it look after every bank sync (keeping whatever
    /// else listens). Sample data and UI tests get the switch but no hook.
    static func start(in environment: AppEnvironment) {
        let repository = environment.transactionRepository
        let settings = environment.settings
        let service = SubscriptionChangeAlertService(
            payments: { now in
                let start = Calendar.current.date(byAdding: .day, value: -historyDays, to: now) ?? now
                return RecurringPaymentDetector.detect(in: repository.transactions(from: start, to: now.addingTimeInterval(86_400)), now: now)
            },
            hidden: { settings.hiddenRegularPayments },
            displayName: { MerchantRenameStore.displayName(for: $0) },
            scheduler: environment.notificationScheduler, defaults: environment.defaults,
            isSampleData: environment.isUITesting)
        current = service
        guard !environment.isUITesting else { return }
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [service] in
            synced?()
            Task { await service.check() }
        }
    }

    nonisolated static func notificationID(_ change: RegularPaymentChange) -> String { notificationPrefix + change.key }

    /// The regular payment a notification of this kind is about, for its tap. Nil for any other.
    nonisolated static func paymentID(fromNotificationID id: String) -> String? {
        guard id.hasPrefix(notificationPrefix) else { return nil }
        let key = String(id.dropFirst(notificationPrefix.count))
        if key.hasPrefix("new|") { return String(key.dropFirst(4)) }
        guard key.hasPrefix("rise|"), let lastBar = key.lastIndex(of: "|") else { return nil }
        let rest = key[key.index(key.startIndex, offsetBy: 5)..<lastBar]
        return rest.isEmpty ? nil : String(rest)
    }

    /// Turns the alerts on (asking for permission first) or off. Returns whether they're on. Turning
    /// them on doesn't alert about what's already there: only changes from now on.
    @discardableResult
    func setEnabled(_ enabled: Bool) async -> Bool {
        if enabled, !(await scheduler.requestAuthorization()) {
            settings.isEnabled = false
            return false
        }
        settings.isEnabled = enabled
        if enabled, !isSampleData {
            settings.sentKeys.formUnion(RegularPaymentChange.changes(in: payments(now()), hidden: hidden(), now: now()).map(\.key))
        }
        return enabled
    }

    /// Sends one notification for each change not sent before.
    func check() async {
        guard settings.isEnabled, !isSampleData else { return }
        let current = now()
        let due = RegularPaymentChange.changes(in: payments(current), hidden: hidden(), now: current)
            .filter { !settings.sentKeys.contains($0.key) }
        guard !due.isEmpty else { return }
        // Recorded first: a second sync finishing meanwhile mustn't send them twice.
        settings.sentKeys.formUnion(due.map(\.key))
        for change in due {
            let text = change.text(displayName: displayName)
            await scheduler.deliver(id: Self.notificationID(change), title: text.title, body: text.body)
        }
    }
}

/// A change in a regular payment worth telling the user about.
struct RegularPaymentChange: Equatable {
    enum Kind: Equatable {
        /// The latest charge is `riseMinor` more than the one before.
        case priceRise(riseMinor: Int)
        /// Found for the first time (it has only just been paid often enough to count as regular).
        case new
    }

    let payment: RecurringPayment
    let kind: Kind

    /// Only charges this recent are told about, so an old rise found late isn't news.
    static let recentDays = 7
    /// Rises smaller than this (in pence) aren't worth a notification.
    static let minimumRiseMinor = 50

    /// Identifies the change, so it's sent once: a rise per charge, a new payment once.
    var key: String {
        switch kind {
        case .priceRise: return "rise|\(payment.id)|\(Int(payment.lastPaid.timeIntervalSince1970 / 86_400))"
        case .new: return "new|\(payment.id)"
        }
    }

    /// The regular payment's id, for the notification's tap (its page).
    var paymentID: String { payment.id }

    static func changes(in payments: [RecurringPayment], hidden: Set<String>, now: Date) -> [RegularPaymentChange] {
        payments.compactMap { payment in
            guard !hidden.contains(payment.id), payment.category != .income,
                  now.timeIntervalSince(payment.lastPaid) <= Double(recentDays) * 86_400 else { return nil }
            if let rise = payment.priceRiseMinor, rise >= minimumRiseMinor {
                return RegularPaymentChange(payment: payment, kind: .priceRise(riseMinor: rise))
            }
            if payment.isNew(now: now), payment.occurrences <= payment.cadence.minimumOccurrencesForAlerts {
                return RegularPaymentChange(payment: payment, kind: .new)
            }
            return nil
        }
    }

    func text(displayName: (String) -> String) -> (title: String, body: String) {
        let merchant = displayName(payment.merchant)
        let amount = MoneyFormatting.string(minorUnits: payment.amountMinor)
        switch kind {
        case .priceRise(let rise):
            let before = MoneyFormatting.string(minorUnits: payment.amountMinor - rise)
            return (String(localized: "\(merchant) went up"),
                    String(localized: "\(merchant) took \(amount), up from \(before). Tap to see the payment."))
        case .new:
            return (String(localized: "New regular payment: \(merchant)"),
                    String(localized: "DayLedger has seen \(merchant) take \(amount) more than once. Tap to see it, or hide it if it isn't regular."))
        }
    }
}

private extension RecurringPayment.Cadence {
    /// A payment counts as newly found while it has no more than this many charges.
    var minimumOccurrencesForAlerts: Int {
        switch self {
        case .weekly: return 3
        case .monthly, .yearly: return 2
        }
    }
}

/// The alerts' switch (off at first) and what's been sent, kept in the app's defaults.
@MainActor
final class SubscriptionChangeAlertSettings {
    nonisolated static let enabledKey = "subscriptionChangeAlert.enabled"
    nonisolated static let sentKey = "subscriptionChangeAlert.sent"
    /// The newest keys kept, so the list doesn't grow forever.
    nonisolated static let keptKeys = 200

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    var sentKeys: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.sentKey) ?? []) }
        set {
            let kept = (defaults.stringArray(forKey: Self.sentKey) ?? []).filter(newValue.contains)
            let added = newValue.subtracting(kept).sorted()
            defaults.set(Array((kept + added).suffix(Self.keptKeys)), forKey: Self.sentKey)
        }
    }
}
