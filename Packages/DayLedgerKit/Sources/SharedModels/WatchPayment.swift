import Foundation

/// A cash payment added on the Apple Watch, sent to the iPhone over WatchConnectivity and saved
/// there like one added with Today's + (`ManualPaymentIntents`).
///
/// This file uses Foundation only, because the watch app compiles it directly instead of linking
/// SharedModels (see project.yml). Keep it that way.
public struct WatchPaymentRequest: Codable, Equatable, Sendable, Identifiable {
    /// Made on the watch, so a payment sent twice (a message, then the queued copy) is saved once.
    public var id: String
    public var amountMinor: Int
    public var merchant: String
    /// A category's raw value, from `WatchGlance.AddChoices`.
    public var categoryID: String
    /// When it was added on the watch: the payment's date.
    public var date: Date

    public init(id: String = UUID().uuidString, amountMinor: Int, merchant: String, categoryID: String, date: Date) {
        self.id = id
        self.amountMinor = amountMinor
        self.merchant = merchant
        self.categoryID = categoryID
        self.date = date
    }

    /// The most the watch lets you add, £10,000 (the iPhone checks its own limit too).
    public static let maxAmountMinor = 1_000_000
    /// The longest merchant name sent.
    public static let merchantLimit = 60

    /// Something the iPhone can save: an amount above zero and within the limit, and a merchant.
    public var isValid: Bool {
        amountMinor > 0 && amountMinor <= Self.maxAmountMinor
            && !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The Digital Crown's value in pounds, in 10p steps, as minor units.
    public static func amountMinor(fromCrown pounds: Double) -> Int {
        guard pounds.isFinite, pounds > 0 else { return 0 }
        return min(maxAmountMinor, Int((pounds * 10).rounded()) * 10)
    }

    // MARK: - WatchConnectivity

    /// The message / user-info key the payment travels under.
    public static let messageKey = "watchPayment"
    public static let versionKey = "watchPaymentVersion"
    public static let version = 1

    public var message: [String: Any] {
        var message: [String: Any] = [Self.versionKey: Self.version]
        if let data = try? JSONEncoder().encode(self) { message[Self.messageKey] = data }
        return message
    }

    /// Nil for anything that isn't a payment this version understands.
    public init?(message: [String: Any]) {
        guard let version = message[Self.versionKey] as? Int, version == Self.version,
              let data = message[Self.messageKey] as? Data,
              let request = try? JSONDecoder().decode(WatchPaymentRequest.self, from: data) else { return nil }
        self = request
    }
}

/// The iPhone's answer to a payment sent while it was reachable.
public enum WatchPaymentReply: String, Codable, Sendable {
    case added
    /// Already saved (the same payment sent again).
    case duplicate
    /// No bank is connected on the iPhone, so payments can't be added (as on Today).
    case noBank
    case invalid
    case failed

    public static let replyKey = "watchPaymentReply"

    public var message: [String: Any] { [Self.replyKey: rawValue] }

    public init?(message: [String: Any]) {
        guard let raw = message[Self.replyKey] as? String, let reply = WatchPaymentReply(rawValue: raw) else { return nil }
        self = reply
    }
}
