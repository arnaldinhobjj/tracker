@testable import SharedModels
import XCTest

final class CancelGuidesTests: XCTestCase {
    private func payment(_ merchant: String, _ cadence: RecurringPayment.Cadence, _ pence: Int, previous: Int?) -> RecurringPayment {
        let paid = Date(timeIntervalSince1970: 1_700_000_000)
        return RecurringPayment(merchant: merchant, category: .subscriptions, cadence: cadence, amountMinor: pence, occurrences: 3,
                                lastPaid: paid, nextExpected: paid.addingTimeInterval(30 * 24 * 60 * 60), previousAmountMinor: previous)
    }

    func testFindsAGuideForWellKnownServices() {
        XCTAssertEqual(CancelGuides.guide(for: "Netflix")?.service, "Netflix")
        XCTAssertEqual(CancelGuides.guide(for: "NETFLIX.COM")?.service, "Netflix")
        XCTAssertEqual(CancelGuides.guide(for: "Spotify P2A4B6")?.service, "Spotify")
        XCTAssertEqual(CancelGuides.guide(for: "Apple.Com/Bill")?.service, "Apple")
        XCTAssertEqual(CancelGuides.guide(for: "Now Tv")?.service, "NOW")
        XCTAssertEqual(CancelGuides.guide(for: "OPENAI *CHATGPT SUBSCR")?.service, "ChatGPT")
    }

    func testTheMoreSpecificServiceWins() {
        XCTAssertEqual(CancelGuides.guide(for: "Amazon Prime*2K4")?.service, "Amazon Prime")
        XCTAssertEqual(CancelGuides.guide(for: "Prime Video")?.service, "Amazon Prime")
        XCTAssertEqual(CancelGuides.guide(for: "Amazon")?.service, "Amazon")
        XCTAssertEqual(CancelGuides.guide(for: "Audible UK")?.service, "Audible")
        XCTAssertEqual(CancelGuides.guide(for: "Microsoft*Xbox Game Pass")?.service, "Xbox")
        XCTAssertEqual(CancelGuides.guide(for: "Microsoft 365")?.service, "Microsoft")
        XCTAssertEqual(CancelGuides.guide(for: "Google One")?.service, "Google One")
        XCTAssertEqual(CancelGuides.guide(for: "Google YouTube Premium")?.service, "YouTube Premium")
    }

    func testOnlyWholeWordsInOrderMatch() {
        XCTAssertNil(CancelGuides.guide(for: "Google Play"), "Google alone isn't Google One")
        XCTAssertNil(CancelGuides.guide(for: "Pineapple Cafe"), "Part of a word isn't a match")
        XCTAssertNil(CancelGuides.guide(for: "Buy Now Pay Later"), "NOW needs \"tv\" after it")
        XCTAssertNil(CancelGuides.guide(for: "One Google"), "Words must be in order")
        XCTAssertNil(CancelGuides.guide(for: "PureGym"))
        XCTAssertNil(CancelGuides.guide(for: "Oakfield Lettings"))
        XCTAssertNil(CancelGuides.guide(for: ""))
        XCTAssertNil(CancelGuides.guide(for: " * "))
    }

    func testEveryGuideIsASecureLinkToTheServicesOwnSite() {
        let officialHosts: Set<String> = [
            "help.netflix.com", "support.spotify.com", "support.google.com", "www.amazon.co.uk", "help.audible.co.uk",
            "support.apple.com", "support.xbox.com", "support.microsoft.com", "www.playstation.com", "www.nintendo.co.uk",
            "help.nowtv.com", "helpx.adobe.com", "help.dropbox.com", "support.duolingo.com", "www.linkedin.com", "help.openai.com",
        ]
        XCTAssertFalse(CancelGuides.all.isEmpty)
        for guide in CancelGuides.all {
            XCTAssertEqual(guide.url.scheme, "https", guide.service)
            XCTAssertTrue(officialHosts.contains(guide.url.host ?? ""), "\(guide.service): \(guide.url)")
            XCTAssertFalse(guide.phrases.isEmpty, guide.service)
            XCTAssertFalse(guide.phrases.contains { $0.isEmpty }, guide.service)
        }
        XCTAssertEqual(Set(CancelGuides.all.map(\.service)).count, CancelGuides.all.count, "Each service is listed once")
    }

    func testEveryGuideIsFoundByItsOwnPhrases() {
        // A phrase that an earlier, broader guide swallows would never be reached.
        for guide in CancelGuides.all {
            for phrase in guide.phrases {
                XCTAssertEqual(CancelGuides.guide(for: phrase.joined(separator: " "))?.service, guide.service)
            }
        }
    }

    func testPriceRises() {
        let payments = [
            payment("Netflix", .monthly, 1_299, previous: 1_099),      // +£2.00 a month: £24 a year
            payment("Gym", .weekly, 600, previous: 550),               // +50p a week: £26 a year
            payment("Insurance", .yearly, 13_000, previous: 12_000),   // +£10 a year
            payment("Spotify", .monthly, 1_199, previous: nil),
            payment("Cheaper", .monthly, 900, previous: 1_000),
        ]
        let rises = RecurringPaymentDetector.priceRises(payments)
        XCTAssertEqual(rises.map(\.payment.merchant), ["Gym", "Netflix", "Insurance"], "The biggest yearly rise first")
        XCTAssertEqual(rises.map(\.yearlyRiseMinor), [2_600, 2_400, 1_000])
        XCTAssertEqual(rises.map(\.riseMinor), [50, 200, 1_000])
        XCTAssertEqual(rises.map(\.previousAmountMinor), [550, 1_099, 12_000])
        XCTAssertEqual(rises.map(\.percent), [9, 18, 8])
        XCTAssertEqual(rises.reduce(0) { $0 + $1.yearlyRiseMinor }, RecurringPaymentDetector.yearlyPriceRiseMinor(payments))
        XCTAssertTrue(RecurringPaymentDetector.priceRises([]).isEmpty)
    }

    func testPriceRiseTiesAndSmallRises() {
        let rises = RecurringPaymentDetector.priceRises([
            payment("Zed", .monthly, 1_100, previous: 1_000),
            payment("Alpha", .monthly, 1_100, previous: 1_000),
            payment("Tiny", .yearly, 100_001, previous: 100_000),
        ])
        XCTAssertEqual(rises.map(\.payment.merchant), ["Alpha", "Zed", "Tiny"], "Ties go by name")
        XCTAssertEqual(rises.last?.percent, 1, "A small rise is never shown as 0%")
    }
}
