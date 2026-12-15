import Foundation

/// A payment that repeats on a schedule: a subscription, a membership, a bill.
public struct RecurringPayment: Hashable, Sendable, Identifiable {
    public enum Cadence: String, Sendable, Hashable, CaseIterable {
        case weekly, monthly, yearly

        /// Typical days between payments.
        var days: Int {
            switch self {
            case .weekly: return 7
            case .monthly: return 30
            case .yearly: return 365
            }
        }

        /// Gaps (in days) that still count as this cadence: banks post a day or two late, and
        /// months differ in length.
        var allowedGaps: ClosedRange<Int> {
            switch self {
            case .weekly: return 6...8
            case .monthly: return 26...35
            case .yearly: return 350...380
            }
        }

        /// How many payments are needed before it's called recurring.
        var minimumOccurrences: Int {
            switch self {
            case .weekly: return 3
            case .monthly, .yearly: return 2
            }
        }
    }

    public var merchant: String
    public var category: SpendCategory
    public var cadence: Cadence
    /// The latest amount (in minor units): what the next payment will most likely be.
    public var amountMinor: Int
    public var occurrences: Int
    public var lastPaid: Date
    public var nextExpected: Date
    /// The amount of the payment before the latest, when it was different (a price change).
    public var previousAmountMinor: Int?
    /// The first payment DayLedger has from it.
    public var firstPaid: Date?

    public var id: String { "\(merchant.lowercased())|\(cadence.rawValue)" }

    public init(merchant: String, category: SpendCategory, cadence: Cadence, amountMinor: Int, occurrences: Int,
                lastPaid: Date, nextExpected: Date, previousAmountMinor: Int? = nil, firstPaid: Date? = nil) {
        self.merchant = merchant
        self.category = category
        self.cadence = cadence
        self.amountMinor = amountMinor
        self.occurrences = occurrences
        self.lastPaid = lastPaid
        self.nextExpected = nextExpected
        self.previousAmountMinor = previousAmountMinor
        self.firstPaid = firstPaid
    }

    /// Payments this recent are new: often a free trial that has turned into a subscription.
    public static let newForDays = 45

    /// Whether the first payment was in the last `newForDays` days.
    public func isNew(now: Date) -> Bool {
        guard let firstPaid else { return false }
        return now.timeIntervalSince(firstPaid) < Double(Self.newForDays) * 24 * 60 * 60
    }

    /// How much the latest payment went up by, if it did.
    public var priceRiseMinor: Int? {
        guard let previousAmountMinor, amountMinor > previousAmountMinor else { return nil }
        return amountMinor - previousAmountMinor
    }

    /// What it costs over a year: 12 monthly payments, 52 weekly ones or the yearly one.
    public var yearlyCostMinor: Int {
        switch cadence {
        case .monthly: return amountMinor * 12
        case .weekly: return amountMinor * 52
        case .yearly: return amountMinor
        }
    }

    /// Roughly what it costs per month, for totals (a yearly £120 is £10, a weekly £5 is £21.67).
    public var monthlyCostMinor: Int {
        switch cadence {
        case .monthly: return amountMinor
        case .weekly: return Int((Double(amountMinor) * 52 / 12).rounded())
        case .yearly: return Int((Double(amountMinor) / 12).rounded())
        }
    }
}

/// Finds recurring payments in transaction history: the same merchant charging about the same
/// amount (within 15%, so price rises still count) at a regular interval.
public enum RecurringPaymentDetector {
    /// Amounts within this fraction of each other count as "the same" payment.
    static let amountTolerance = 0.15

    /// Recurring payments still active at `now` (not overdue by more than half a cycle plus a
    /// few days), soonest next payment first.
    public static func detect(in transactions: [BankTransaction], now: Date, calendar: Calendar = .current) -> [RecurringPayment] {
        let payments = transactions.filter { SpendingCalculator.isSpend($0) && !$0.isPending }
        let byMerchant = Dictionary(grouping: payments) { merchantKey($0.merchant) }

        var found: [RecurringPayment] = []
        for (_, merchantPayments) in byMerchant {
            // A merchant can have more than one plan (e.g. two subscriptions): cluster by amount.
            for cluster in clusters(merchantPayments.sorted { $0.timestamp < $1.timestamp }) {
                if let payment = recurring(cluster, now: now, calendar: calendar) {
                    found.append(payment)
                }
            }
        }
        return found.sorted { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
    }

    /// Payments expected from the start of today up to `days` days ahead, soonest first (one
    /// already overdue isn't listed: it may have stopped, or the bank hasn't sent it yet).
    public static func upcoming(_ payments: [RecurringPayment], now: Date, withinDays days: Int = 7,
                                calendar: Calendar = .current) -> [RecurringPayment] {
        let today = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: days + 1, to: today) else { return [] }
        return payments
            .filter { $0.nextExpected >= today && $0.nextExpected < end }
            .sorted { $0.nextExpected != $1.nextExpected ? $0.nextExpected < $1.nextExpected : $0.merchant < $1.merchant }
    }

    /// "NETFLIX.COM" and "Netflix" are the same merchant.
    static func merchantKey(_ merchant: String) -> String {
        let tokens = MerchantNameNormaliser.tokens(merchant)
        return tokens.isEmpty ? merchant.lowercased() : tokens.joined(separator: " ")
    }

    /// Groups payments (oldest first) whose amounts are within the tolerance of the group's latest.
    static func clusters(_ payments: [BankTransaction]) -> [[BankTransaction]] {
        var groups: [[BankTransaction]] = []
        for payment in payments {
            if let index = groups.firstIndex(where: { isSimilar($0.last!.amountMinor, payment.amountMinor) }) {
                groups[index].append(payment)
            } else {
                groups.append([payment])
            }
        }
        return groups
    }

    static func isSimilar(_ a: Int, _ b: Int) -> Bool {
        let larger = max(a, b)
        guard larger > 0 else { return true }
        return Double(abs(a - b)) / Double(larger) <= amountTolerance
    }

    /// The cadence that every gap between payments fits, if any. One payment per day at most
    /// (a merchant charging twice on a day is two purchases, not a schedule).
    static func recurring(_ payments: [BankTransaction], now: Date, calendar: Calendar) -> RecurringPayment? {
        var days: [Date] = []
        for payment in payments {
            let day = calendar.startOfDay(for: payment.timestamp)
            if days.last != day { days.append(day) }
        }
        guard days.count >= 2, let latest = payments.last, let last = days.last else { return nil }
        let gaps = zip(days, days.dropFirst()).compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }

        for cadence in RecurringPayment.Cadence.allCases where days.count >= cadence.minimumOccurrences {
            guard gaps.allSatisfy({ cadence.allowedGaps.contains($0) }) else { continue }
            let next: Date?
            switch cadence {
            case .weekly: next = calendar.date(byAdding: .day, value: 7, to: last)
            case .monthly: next = calendar.date(byAdding: .month, value: 1, to: last)
            case .yearly: next = calendar.date(byAdding: .year, value: 1, to: last)
            }
            guard let next else { return nil }
            // Stopped: no payment for well over a cycle.
            let grace = cadence.days / 2 + 3
            guard let cutoff = calendar.date(byAdding: .day, value: grace, to: next), now <= cutoff else { return nil }
            let previous = payments.dropLast().last.map(\.amountMinor)
            return RecurringPayment(merchant: latest.merchant, category: latest.category, cadence: cadence,
                                    amountMinor: latest.amountMinor, occurrences: days.count, lastPaid: latest.timestamp,
                                    nextExpected: next,
                                    previousAmountMinor: previous == latest.amountMinor ? nil : previous,
                                    firstPaid: payments.first?.timestamp)
        }
        return nil
    }

    /// Total monthly cost of `payments`.
    public static func monthlyTotalMinor(_ payments: [RecurringPayment]) -> Int {
        payments.reduce(0) { $0 + $1.monthlyCostMinor }
    }

    public static func yearlyTotalMinor(_ payments: [RecurringPayment]) -> Int {
        payments.reduce(0) { $0 + $1.yearlyCostMinor }
    }

    /// What each category's regular payments cost a year, most expensive first.
    public static func yearlyByCategory(_ payments: [RecurringPayment]) -> [CategorySpend] {
        Dictionary(payments.map { ($0.category, $0.yearlyCostMinor) }, uniquingKeysWith: +)
            .map { CategorySpend(category: $0.key, amountMinor: $0.value) }
            .sorted { $0.amountMinor != $1.amountMinor ? $0.amountMinor > $1.amountMinor : $0.category.rawValue < $1.category.rawValue }
    }
}

/// Whether a regular payment is a subscription (a service you signed up to and could cancel) or
/// a bill (rent, energy, council tax, phone and everything else that keeps the home running).
public enum RegularPaymentKind: String, Sendable, Hashable, CaseIterable {
    case subscription, bill

    /// What DayLedger calls a payment before anyone says otherwise: a subscription when it's in
    /// Subscriptions or is a service with a cancel guide, otherwise a bill.
    public static func suggested(for payment: RecurringPayment) -> RegularPaymentKind {
        if payment.category == .subscriptions || CancelGuides.guide(for: payment.merchant) != nil {
            return .subscription
        }
        return .bill
    }

    /// The other kind, for "Move to Bills" and "Move to Subscriptions".
    public var other: RegularPaymentKind { self == .subscription ? .bill : .subscription }
}

/// Regular payments split into subscriptions and bills, each next payment first, with what each
/// group costs a month and a year.
public struct RegularPaymentSplit: Hashable, Sendable {
    public var subscriptions: [RecurringPayment]
    public var bills: [RecurringPayment]

    public init(subscriptions: [RecurringPayment], bills: [RecurringPayment]) {
        self.subscriptions = subscriptions
        self.bills = bills
    }

    public func payments(_ kind: RegularPaymentKind) -> [RecurringPayment] {
        kind == .subscription ? subscriptions : bills
    }

    public func monthlyTotalMinor(_ kind: RegularPaymentKind) -> Int {
        RecurringPaymentDetector.monthlyTotalMinor(payments(kind))
    }

    public func yearlyTotalMinor(_ kind: RegularPaymentKind) -> Int {
        RecurringPaymentDetector.yearlyTotalMinor(payments(kind))
    }
}

/// The kinds people chose for their regular payments, by payment id. Only choices that differ
/// from the suggested kind are kept, so a payment switched back follows the rule again.
public struct RegularPaymentKinds: Hashable, Sendable {
    /// Where the choices are stored in the app's settings (cleared by "Delete all my data").
    public static let defaultsKey = "regularPayments.kinds"

    public private(set) var chosen: [String: RegularPaymentKind]

    public init(chosen: [String: RegularPaymentKind] = [:]) {
        self.chosen = chosen
    }

    /// The choices stored in `defaults`; unreadable entries are skipped.
    public init(defaults: UserDefaults) {
        let stored = defaults.dictionary(forKey: Self.defaultsKey) as? [String: String] ?? [:]
        chosen = stored.compactMapValues(RegularPaymentKind.init(rawValue:))
    }

    public func save(to defaults: UserDefaults) {
        if chosen.isEmpty {
            defaults.removeObject(forKey: Self.defaultsKey)
        } else {
            defaults.set(chosen.mapValues(\.rawValue), forKey: Self.defaultsKey)
        }
    }

    /// The kind someone chose for `payment`, or the suggested one.
    public func kind(of payment: RecurringPayment) -> RegularPaymentKind {
        chosen[payment.id] ?? RegularPaymentKind.suggested(for: payment)
    }

    public mutating func set(_ kind: RegularPaymentKind, for payment: RecurringPayment) {
        chosen[payment.id] = kind == RegularPaymentKind.suggested(for: payment) ? nil : kind
    }

    /// `payments` split by kind, each group keeping the order it was given in.
    public func split(_ payments: [RecurringPayment]) -> RegularPaymentSplit {
        var split = RegularPaymentSplit(subscriptions: [], bills: [])
        for payment in payments {
            switch kind(of: payment) {
            case .subscription: split.subscriptions.append(payment)
            case .bill: split.bills.append(payment)
            }
        }
        return split
    }
}
