import Foundation
import Observation
import SharedModels

/// "Waiting for a refund" on a payment's page (`ExpectedRefunds`). After each bank sync, a refund
/// from the same merchant marks the payment received; one reminder comes 14 days after a payment
/// is marked, if no refund has matched by then, and opens the payment. Insights lists what's
/// still owed back. Kept on this iPhone; reminders never for sample data.
@MainActor
@Observable
final class RefundTrackerService {
    nonisolated static let notificationPrefix = "app.dayledger.refund."

    /// The running app's instance (set by `start(in:)`).
    static var current: RefundTrackerService?

    private(set) var refunds: ExpectedRefunds

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let transactions: (_ from: Date, _ to: Date) -> [BankTransaction]
    @ObservationIgnored private let scheduler: NotificationScheduling
    @ObservationIgnored private let displayName: (String) -> String
    @ObservationIgnored private let isSampleData: Bool
    @ObservationIgnored private let now: () -> Date

    init(defaults: UserDefaults, transactions: @escaping (_ from: Date, _ to: Date) -> [BankTransaction],
         scheduler: NotificationScheduling, displayName: @escaping (String) -> String = { $0 },
         isSampleData: Bool, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.transactions = transactions
        self.scheduler = scheduler
        self.displayName = displayName
        self.isSampleData = isSampleData
        self.now = now
        refunds = ExpectedRefunds.load(from: defaults)
    }

    /// Creates the running app's instance and has it look for refunds after every bank sync
    /// (keeping whatever else listens).
    static func start(in environment: AppEnvironment) {
        let repository = environment.transactionRepository
        let service = RefundTrackerService(defaults: environment.defaults,
                                           transactions: { repository.transactions(from: $0, to: $1) },
                                           scheduler: environment.notificationScheduler,
                                           displayName: { MerchantRenameStore.displayName(for: $0) },
                                           isSampleData: environment.isUITesting)
        current = service
        let synced = environment.transactionSync.onSynced
        environment.transactionSync.onSynced = { [service] in
            synced?()
            service.check()
        }
    }

    nonisolated static func notificationID(for item: ExpectedRefunds.Item) -> String { notificationPrefix + item.paymentKey }

    /// The payment (its `LargePaymentAlertService` key) a reminder is about, for its tap.
    nonisolated static func paymentKey(fromNotificationID id: String) -> String? {
        guard id.hasPrefix(notificationPrefix) else { return nil }
        let key = String(id.dropFirst(notificationPrefix.count))
        return key.isEmpty ? nil : key
    }

    func item(for paymentID: String) -> ExpectedRefunds.Item? { refunds.item(for: paymentID) }

    /// Starts waiting for money back for `payment` (`expectedMinor` nil: all of it), and schedules
    /// the reminder (asking for notification permission first).
    func expect(_ payment: BankTransaction, expectedMinor: Int?) async {
        guard let item = refunds.expect(payment, expectedMinor: expectedMinor,
                                        paymentKey: LargePaymentAlertService.key(payment), now: now()) else { return }
        refunds.save(to: defaults)
        // A refund already in DayLedger settles it straight away.
        check()
        guard refunds.item(for: item.id)?.isReceived == false, !isSampleData else { return }
        guard await scheduler.requestAuthorization() else { return }
        let (title, body) = Self.reminderText(for: item, displayName: displayName)
        let date = max(ExpectedRefunds.reminderDate(for: item), now().addingTimeInterval(60))
        await scheduler.schedule(id: Self.notificationID(for: item), title: title, body: body, at: date)
    }

    /// Stops waiting, and cancels the reminder.
    func stopWaiting(paymentID: String) {
        guard let item = refunds.item(for: paymentID) else { return }
        scheduler.cancel(id: Self.notificationID(for: item))
        refunds.remove(paymentID: paymentID)
        refunds.save(to: defaults)
    }

    /// Marks payments whose refund has come in, and cancels their reminders.
    func check() {
        var updated = refunds
        var found: [BankTransaction] = []
        if let earliest = refunds.earliestPaymentDate {
            found = transactions(earliest, now().addingTimeInterval(86_400))
        }
        // With nothing outstanding this still forgets old received refunds.
        let received = updated.match(found, now: now())
        for item in received { scheduler.cancel(id: Self.notificationID(for: item)) }
        if updated != refunds {
            refunds = updated
            refunds.save(to: defaults)
        }
    }

    static func reminderText(for item: ExpectedRefunds.Item, displayName: (String) -> String) -> (String, String) {
        let name = displayName(item.merchant)
        return (String(localized: "Still waiting for a refund?"),
                String(localized: "\(MoneyFormatting.string(minorUnits: item.owedMinor)) from \(name) hasn't come back yet. Contact them if it should have."))
    }
}
