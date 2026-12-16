import Foundation
import SharedModels

/// Settings → Notifications → Large payments: a notification for each payment over an amount the
/// user picks, after the bank update that brings it in. Worked out on this iPhone; nothing is sent
/// anywhere.
@MainActor
final class LargePaymentAlertService {
    /// Payments this recent are checked (a bank can take a day or two to send one).
    static let lookbackDays = 3
    static let thresholds = [2_500, 5_000, 10_000, 25_000, 50_000, 100_000]

    private let settings: AppSettings
    private let repository: TransactionRepository
    private let scheduler: NotificationScheduling
    private let calendar: Calendar

    init(settings: AppSettings, repository: TransactionRepository, scheduler: NotificationScheduling, calendar: Calendar = .current) {
        self.settings = settings
        self.repository = repository
        self.scheduler = scheduler
        self.calendar = calendar
    }

    /// Turns alerts on (asking for permission first) or off. Payments already in DayLedger when
    /// they're turned on don't send an alert. Returns whether they are on.
    @discardableResult
    func setEnabled(_ enabled: Bool, now: Date = Date()) async -> Bool {
        if enabled, !(await scheduler.requestAuthorization()) {
            settings.largePaymentAlertsEnabled = false
            return false
        }
        settings.largePaymentAlertsEnabled = enabled
        if enabled {
            settings.largePaymentAlertsSent = Set(due(now: now).map(Self.key))
        }
        return enabled
    }

    /// Changing the amount doesn't alert for payments already in DayLedger either.
    func setThreshold(_ minor: Int, now: Date = Date()) {
        settings.largePaymentThresholdMinor = minor
        settings.largePaymentAlertsSent.formUnion(due(now: now).map(Self.key))
    }

    /// Sends an alert for each recent large payment not alerted yet.
    func check(now: Date = Date()) async {
        guard settings.largePaymentAlertsEnabled else { return }
        let payments = due(now: now)
        // Keys of payments that have left the window aren't needed any more.
        let current = Set(payments.map(Self.key))
        var sent = settings.largePaymentAlertsSent.intersection(current)
        for payment in payments where !sent.contains(Self.key(payment)) {
            let key = Self.key(payment)
            let (title, body) = Self.text(for: payment)
            await scheduler.deliver(id: NotificationRoute.largePaymentPrefix + key, title: title, body: body)
            sent.insert(key)
        }
        if sent != settings.largePaymentAlertsSent { settings.largePaymentAlertsSent = sent }
    }

    /// Recent spending at or over the threshold, oldest first.
    private func due(now: Date) -> [BankTransaction] {
        let start = calendar.date(byAdding: .day, value: -Self.lookbackDays, to: calendar.startOfDay(for: now)) ?? now
        let threshold = settings.largePaymentThresholdMinor
        return repository.transactions(from: start, to: now.addingTimeInterval(86_400))
            .filter { SpendingCalculator.isSpend($0) && $0.amountMinor >= threshold }
            .sorted { $0.timestamp < $1.timestamp }
    }

    /// The same payment, pending or settled (the bank gives them different ids and can change the
    /// date), gets one alert: so does a second identical payment within the few days checked, which
    /// is rare for large amounts and better than a duplicate.
    static func key(_ transaction: BankTransaction) -> String {
        "\(transaction.accountID)|\(MerchantCategoryRule.key(for: transaction.merchant))|\(transaction.amountMinor)"
    }

    /// The payment an alert was about: the newest with that key (the settled one, once it has
    /// replaced the pending one the alert was sent for). Only money going out counts: a refund
    /// from the same merchant for the same amount has the same key and is newer.
    static func transaction(forKey key: String, in transactions: [BankTransaction]) -> BankTransaction? {
        transactions.filter { $0.direction == .debit && Self.key($0) == key }.max { $0.timestamp < $1.timestamp }
    }

    static func text(for transaction: BankTransaction) -> (title: String, body: String) {
        let amount = MoneyFormatting.string(minorUnits: transaction.amountMinor)
        return (String(localized: "Large payment"), String(localized: "\(amount) at \(MerchantRenames.shown(transaction.merchant))."))
    }
}
