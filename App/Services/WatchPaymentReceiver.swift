import Foundation
import SharedModels

/// Saves cash payments added on the Apple Watch (`WatchPaymentRequest`), the same way as Today's
/// + (`ManualPaymentIntents`): they count in spending, budgets and the widget, and sync. A payment
/// can arrive twice (as a message and as the queued copy), so the ids of the latest ones are kept
/// and a repeat is ignored. Never in UI tests, sample data or the developer account.
@MainActor
final class WatchPaymentReceiver {
    private let defaults: UserDefaults
    private let add: (WatchPaymentRequest) -> AddPaymentOutcome?

    /// - Parameter add: Saves the payment; nil when payments can't be saved at all.
    init(defaults: UserDefaults, add: @escaping (WatchPaymentRequest) -> AddPaymentOutcome?) {
        self.defaults = defaults
        self.add = add
    }

    static func start(in environment: AppEnvironment) {
        // Sample data swaps the environment: a payment from the watch must never land in it.
        guard !environment.isUITesting, !environment.account.isDeveloperAccount else {
            WatchSender.receivePayment = nil
            return
        }
        let intents = ManualPaymentIntents.current
        let receiver = WatchPaymentReceiver(defaults: environment.defaults) { [weak intents] request in
            let category = SpendCategory(rawValue: request.categoryID)
            return intents?.add(amount: Double(request.amountMinor) / 100, merchant: request.merchant,
                                                     category: category, now: request.date)
        }
        WatchSender.receivePayment = { receiver.receive($0) }
        WatchSender.shared.activate()
    }

    /// Saves `request` unless it was saved already.
    func receive(_ request: WatchPaymentRequest) -> WatchPaymentReply {
        guard request.isValid else { return .invalid }
        var received = defaults.stringArray(forKey: Self.receivedKey) ?? []
        guard !received.contains(request.id) else { return .duplicate }
        let reply: WatchPaymentReply
        switch add(request) {
        case .added?: reply = .added
        case .noBank?: reply = .noBank
        case .invalidAmount?, .noMerchant?: reply = .invalid
        case .failed?, .notReady?, nil: reply = .failed
        }
        if reply == .added {
            received.append(request.id)
            defaults.set(Array(received.suffix(Self.keptIDs)), forKey: Self.receivedKey)
        }
        return reply
    }

    static let receivedKey = "watchPayments.receivedIDs"
    /// Enough to cover any payments still queued on the watch.
    static let keptIDs = 100
}
