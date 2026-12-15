import Foundation

/// Where a well-known service explains how to cancel: its own help page.
public struct CancelGuide: Hashable, Sendable, Identifiable {
    /// The service's name, as shown in the link: "Netflix".
    public let service: String
    /// The service's own page about cancelling.
    public let url: URL
    /// Word sequences that identify the service in a merchant name: any one of them is enough.
    /// Each is lower-cased and must appear as whole words, in order ("google one" doesn't match
    /// "Google Play").
    let phrases: [[String]]

    public var id: String { service }

    init(_ service: String, _ url: String, phrases: [String]) {
        self.service = service
        // Every address in the bundled list is a literal checked by the unit tests.
        self.url = URL(string: url)!
        self.phrases = phrases.map { $0.split(separator: " ").map(String.init) }
    }
}

/// A bundled list of official "how to cancel" pages for well-known services, matched against
/// the merchant name of a regular payment. Nothing is looked up online: the list ships with the app.
///
/// Every address is the service's own help page, checked in December 2026. Services whose
/// official page couldn't be confirmed are left out rather than guessed.
public enum CancelGuides {
    /// More specific services come first, so "Microsoft*Xbox" gets the Xbox page and
    /// "Amazon Prime" the Prime one.
    public static let all: [CancelGuide] = [
        CancelGuide("Netflix", "https://help.netflix.com/en/node/407", phrases: ["netflix"]),
        CancelGuide("Spotify", "https://support.spotify.com/us/article/cancel-premium/", phrases: ["spotify"]),
        CancelGuide("YouTube Premium", "https://support.google.com/youtube/answer/6308278", phrases: ["youtube", "youtubepremium"]),
        CancelGuide("Google One", "https://support.google.com/googleone/answer/9056360", phrases: ["google one", "googleone"]),
        CancelGuide("Amazon Prime", "https://www.amazon.co.uk/gp/help/customer/display.html?nodeId=GTJQ7QZY7QL2HK4Y",
                    phrases: ["amazon prime", "amznprime", "prime video"]),
        CancelGuide("Audible", "https://help.audible.co.uk/s/article/cancel-membership", phrases: ["audible"]),
        CancelGuide("Amazon", "https://www.amazon.co.uk/gp/help/customer/display.html?nodeId=GU8AWX4GDKM7QGTE",
                    phrases: ["amazon", "amzn"]),
        CancelGuide("Apple", "https://support.apple.com/en-gb/118428", phrases: ["apple"]),
        CancelGuide("Xbox", "https://support.xbox.com/en-GB/help/subscriptions-billing/manage-subscriptions/cancel-recurring-billing-or-subscription",
                    phrases: ["xbox"]),
        CancelGuide("Microsoft", "https://support.microsoft.com/en-gb/accounts-billing/subscriptions/cancel-your-microsoft-subscription",
                    phrases: ["microsoft", "msft"]),
        CancelGuide("PlayStation", "https://www.playstation.com/en-gb/support/subscriptions/cancel-playstation-plus/",
                    phrases: ["playstation"]),
        CancelGuide("Nintendo Switch Online",
                    "https://www.nintendo.co.uk/Support/Nintendo-Switch/How-to-Adjust-or-Terminate-Nintendo-Switch-Online-Automatic-Renewal-Settings-1434298.html",
                    phrases: ["nintendo"]),
        CancelGuide("NOW", "https://help.nowtv.com/article/how-do-i-cancel-now", phrases: ["now tv", "nowtv"]),
        CancelGuide("Adobe", "https://helpx.adobe.com/uk/manage-account/using/cancel-subscription.html", phrases: ["adobe"]),
        CancelGuide("Dropbox", "https://help.dropbox.com/plans/downgrade-dropbox-individual-plans", phrases: ["dropbox"]),
        CancelGuide("Duolingo", "https://support.duolingo.com/hc/en-us/articles/115004068123-How-do-I-cancel-my-Super-Duolingo-subscription",
                    phrases: ["duolingo"]),
        CancelGuide("LinkedIn Premium", "https://www.linkedin.com/help/linkedin/answer/a545578", phrases: ["linkedin"]),
        CancelGuide("Sky", "https://www.sky.com/help/articles/remove-a-package-or-cancel-your-subscription",
                    phrases: ["sky digital", "sky uk", "sky tv", "sky subscription", "sky subscriptions", "sky broadband",
                              "sky glass", "sky stream"]),
        CancelGuide("DAZN", "https://www.dazn.com/en-GB/help/articles/16194539395613-how-do-i-cancel-my-subscription",
                    phrases: ["dazn"]),
        CancelGuide("ITVX Premium",
                    "https://help.itv.com/support/solutions/articles/204000074008-how-do-i-cancel-my-itvx-premium-subscription-",
                    phrases: ["itvx", "itv premium", "itv hub"]),
        CancelGuide("Crunchyroll", "https://help.crunchyroll.com/hc/en-us/articles/17931128982164-How-do-I-cancel-my-membership-",
                    phrases: ["crunchyroll"]),
        CancelGuide("PureGym", "https://www.puregym.com/how-do-i-cancel-my-monthly-membership",
                    phrases: ["puregym", "pure gym"]),
        CancelGuide("The Gym Group",
                    "https://support.thegymgroup.com/support/solutions/articles/44002527835-how-do-i-cancel-my-monthly-membership-",
                    phrases: ["gym group", "thegymgroup"]),
        CancelGuide("Deliveroo Plus", "https://deliveroo.co.uk/faq", phrases: ["deliveroo plus", "deliverooplus"]),
        CancelGuide("ChatGPT", "https://help.openai.com/en/articles/7232927-canceling-your-chatgpt-subscription",
                    phrases: ["chatgpt", "openai"]),
    ]

    /// The guide for a merchant ("NETFLIX.COM", "Amazon Prime*2K4"), or nil when it isn't a
    /// service on the list.
    public static func guide(for merchant: String) -> CancelGuide? {
        let words = words(in: merchant)
        guard !words.isEmpty else { return nil }
        return all.first { guide in guide.phrases.contains { contains($0, in: words) } }
    }

    /// The merchant's words, lower-cased. Unlike `MerchantNameNormaliser.tokens`, nothing is
    /// dropped: "one" and "now" matter here.
    static func words(in merchant: String) -> [String] {
        merchant.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    private static func contains(_ phrase: [String], in words: [String]) -> Bool {
        guard !phrase.isEmpty, words.count >= phrase.count else { return false }
        return (0...(words.count - phrase.count)).contains { start in
            Array(words[start..<(start + phrase.count)]) == phrase
        }
    }
}

/// A regular payment whose latest price is higher than the one before.
public struct PriceRise: Hashable, Sendable, Identifiable {
    public let payment: RecurringPayment
    /// What it cost before the rise.
    public let previousAmountMinor: Int
    /// How much each payment went up by.
    public let riseMinor: Int
    /// What the rise adds over a year: 12 monthly payments, 52 weekly ones or the yearly one.
    public let yearlyRiseMinor: Int

    public var id: String { payment.id }

    /// The rise as a whole percentage of the old price (at least 1, so a small rise isn't "0%").
    public var percent: Int {
        guard previousAmountMinor > 0 else { return 0 }
        return max(1, Int((Double(riseMinor) / Double(previousAmountMinor) * 100).rounded()))
    }
}

extension RecurringPaymentDetector {
    /// Payments whose price went up, the one that adds the most over a year first.
    public static func priceRises(_ payments: [RecurringPayment]) -> [PriceRise] {
        payments.compactMap { payment -> PriceRise? in
            guard let previous = payment.previousAmountMinor, let rise = payment.priceRiseMinor else { return nil }
            let perYear: Int
            switch payment.cadence {
            case .weekly: perYear = 52
            case .monthly: perYear = 12
            case .yearly: perYear = 1
            }
            return PriceRise(payment: payment, previousAmountMinor: previous, riseMinor: rise, yearlyRiseMinor: rise * perYear)
        }
        .sorted { $0.yearlyRiseMinor != $1.yearlyRiseMinor ? $0.yearlyRiseMinor > $1.yearlyRiseMinor
                                                           : $0.payment.merchant < $1.payment.merchant }
    }
}
