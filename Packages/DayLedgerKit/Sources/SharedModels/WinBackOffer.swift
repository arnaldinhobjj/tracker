import Foundation

/// A discounted offer the App Store makes to someone whose DayLedger Pro subscription has ended
/// (a StoreKit "win-back offer"), reduced to the values the paywall needs. The App Store decides
/// who is eligible; the app only shows the offer and passes it to the purchase.
public struct WinBackOffer: Equatable, Sendable {
    public enum PaymentMode: Sendable {
        /// Nothing to pay for the offer's duration.
        case freeTrial
        /// `price` is charged every `period`, `periodCount` times.
        case payAsYouGo
        /// `price` is charged once and covers the whole offer.
        case payUpFront
    }

    /// A length of time as the App Store states it, e.g. 1 year or 3 months.
    public struct Period: Equatable, Sendable {
        public enum Unit: Sendable {
            case day, week, month, year
        }

        public var unit: Unit
        public var value: Int

        public init(unit: Unit, value: Int) {
            self.unit = unit
            self.value = value
        }

        /// Length in days for comparing prices: a month counts as 30 days and a year as twelve
        /// months, so a year is exactly twelve times a month.
        var days: Decimal {
            let perUnit: Int
            switch unit {
            case .day: perUnit = 1
            case .week: perUnit = 7
            case .month: perUnit = 30
            case .year: perUnit = 360
            }
            return Decimal(perUnit * value)
        }

        /// "year", "month", "3 months": reads after "your first".
        var ordinalPhrase: String {
            value == 1 ? unitName : countPhrase
        }

        /// "1 year", "3 months".
        var countPhrase: String {
            switch (unit, value) {
            case (.day, 1): return String(localized: "1 day")
            case (.day, _): return String(localized: "\(value) days")
            case (.week, 1): return String(localized: "1 week")
            case (.week, _): return String(localized: "\(value) weeks")
            case (.month, 1): return String(localized: "1 month")
            case (.month, _): return String(localized: "\(value) months")
            case (.year, 1): return String(localized: "1 year")
            case (.year, _): return String(localized: "\(value) years")
            }
        }

        private var unitName: String {
            switch unit {
            case .day: return String(localized: "day")
            case .week: return String(localized: "week")
            case .month: return String(localized: "month")
            case .year: return String(localized: "year")
            }
        }
    }

    /// The offer identifier set in App Store Connect (and in the StoreKit test file).
    public var id: String
    public var paymentMode: PaymentMode
    /// The price per `period` (pay as you go), for the whole offer (pay up front) or zero (free).
    public var price: Decimal
    /// `price` formatted by the App Store, e.g. "£19.99".
    public var displayPrice: String
    /// One billing period of the offer.
    public var period: Period
    /// How many periods the offer lasts.
    public var periodCount: Int

    public init(id: String, paymentMode: PaymentMode, price: Decimal, displayPrice: String, period: Period, periodCount: Int) {
        self.id = id
        self.paymentMode = paymentMode
        self.price = price
        self.displayPrice = displayPrice
        self.period = period
        self.periodCount = periodCount
    }

    /// How long the discounted price lasts in total, e.g. 3 months for three monthly periods.
    public var totalPeriod: Period {
        Period(unit: period.unit, value: period.value * max(periodCount, 1))
    }

    /// What the whole offer costs.
    public var totalPrice: Decimal {
        switch paymentMode {
        case .freeTrial: return 0
        case .payAsYouGo: return price * Decimal(max(periodCount, 1))
        case .payUpFront: return price
        }
    }
}

/// What the paywall says to someone whose subscription has ended.
public struct LapsedPaywallCopy: Equatable, Sendable {
    public var headline: String
    public var subtitle: String
    /// The purchase button's title.
    public var button: String
    /// The price under the button, e.g. "£19.99 for the first year, then £39.99/year".
    public var priceLine: String
    /// A short label for the plan that carries the offer, e.g. "50% off first year". Nil without an offer.
    public var badge: String?
}

public enum WinBack {
    /// Whether to greet the user as a returning subscriber. Any one sign is enough: the server
    /// says the subscription expired, the App Store says so, or the App Store has a win-back offer
    /// for this Apple ID (it only offers those to past subscribers). Never while Pro is active.
    public static func isLapsed(isEntitled: Bool, serverSaysExpired: Bool, storeSaysExpired: Bool, hasOffer: Bool) -> Bool {
        guard !isEntitled else { return false }
        return serverSaysExpired || storeSaysExpired || hasOffer
    }

    /// The offer to show for one plan. The App Store lists the offers this customer may redeem
    /// with the best one first, so the first of those the plan actually has wins.
    public static func bestOffer(eligibleIDs: [String], among offers: [WinBackOffer]) -> WinBackOffer? {
        for id in eligibleIDs {
            if let offer = offers.first(where: { $0.id == id }) { return offer }
        }
        return nil
    }

    /// How much cheaper the offer is than the plan's normal price over the same length of time, as
    /// a whole percentage rounded down (never overstated). Nil when it saves nothing.
    public static func savingPercent(offer: WinBackOffer, regularPrice: Decimal, regularPeriod: WinBackOffer.Period) -> Int? {
        let regularDays = regularPeriod.days
        guard regularPrice > 0, regularDays > 0 else { return nil }
        let regularCost = regularPrice * offer.totalPeriod.days / regularDays
        guard regularCost > 0, offer.totalPrice < regularCost else { return nil }
        var fraction = (regularCost - offer.totalPrice) / regularCost * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &fraction, 0, .down)
        let percent = NSDecimalNumber(decimal: rounded).intValue
        return percent > 0 ? percent : nil
    }

    /// The paywall's wording for a returning subscriber, with or without an offer on the selected plan.
    /// - Parameters:
    ///   - regularDisplayPrice: the plan's normal price as shown elsewhere, e.g. "£39.99/year".
    public static func copy(offer: WinBackOffer?, regularPrice: Decimal, regularPeriod: WinBackOffer.Period,
                            regularDisplayPrice: String) -> LapsedPaywallCopy {
        let headline = String(localized: "Welcome back")
        guard let offer else {
            return LapsedPaywallCopy(headline: headline,
                                     subtitle: String(localized: "Your DayLedger Pro subscription has ended. Resubscribe to turn sync, backup and AI suggestions back on."),
                                     button: String(localized: "Resubscribe"),
                                     priceLine: regularDisplayPrice,
                                     badge: nil)
        }
        let total = offer.totalPeriod
        if offer.paymentMode == .freeTrial {
            return LapsedPaywallCopy(headline: headline,
                                     subtitle: String(localized: "Come back to DayLedger Pro with your first \(total.ordinalPhrase) free."),
                                     button: String(localized: "Resubscribe free for \(total.countPhrase)"),
                                     priceLine: String(localized: "Free for \(total.countPhrase), then \(regularDisplayPrice)"),
                                     badge: String(localized: "\(total.countPhrase) free"))
        }
        let priceLine: String
        if offer.paymentMode == .payAsYouGo, offer.periodCount > 1 {
            priceLine = String(localized: "\(offer.displayPrice) per \(offer.period.ordinalPhrase) for the first \(total.ordinalPhrase), then \(regularDisplayPrice)")
        } else {
            priceLine = String(localized: "\(offer.displayPrice) for the first \(total.ordinalPhrase), then \(regularDisplayPrice)")
        }
        if let saving = savingPercent(offer: offer, regularPrice: regularPrice, regularPeriod: regularPeriod) {
            return LapsedPaywallCopy(headline: headline,
                                     subtitle: String(localized: "Come back to DayLedger Pro and save \(saving)% on your first \(total.ordinalPhrase)."),
                                     button: String(localized: "Resubscribe and save \(saving)%"),
                                     priceLine: priceLine,
                                     badge: String(localized: "\(saving)% off first \(total.ordinalPhrase)"))
        }
        return LapsedPaywallCopy(headline: headline,
                                 subtitle: String(localized: "Come back to DayLedger Pro for \(offer.displayPrice) for your first \(total.ordinalPhrase)."),
                                 button: String(localized: "Resubscribe"),
                                 priceLine: priceLine,
                                 badge: String(localized: "Welcome back offer"))
    }
}
