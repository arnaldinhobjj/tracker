import XCTest
import SharedModels
@testable import DayLedger

/// "Hide amounts" (Today's eye button): what an amount turns into, and where the choice is kept.
final class DiscreetAmountsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        suiteName = "DiscreetAmountsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testOffUntilTurnedOnAndClearedByDeleteAllMyData() {
        XCTAssertFalse(DiscreetAmounts.isOn(in: defaults), "Amounts show to begin with")
        defaults.set(true, forKey: DiscreetAmounts.defaultsKey)
        XCTAssertTrue(DiscreetAmounts.isOn(in: defaults))
        // "Delete all my data" removes every key in environment.defaults.
        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
        XCTAssertFalse(DiscreetAmounts.isOn(in: defaults))
    }

    func testAnAmountIsTheDotsOnlyWhileHidden() {
        XCTAssertEqual(DiscreetAmounts.money(minorUnits: 1_234_56, hidden: false), "£1,234.56")
        XCTAssertEqual(DiscreetAmounts.money(minorUnits: 1_234_56, hidden: true), "••••")
        XCTAssertEqual(DiscreetAmounts.money(minorUnits: 5, hidden: true), "••••", "Every amount the same length")
        XCTAssertEqual(DiscreetAmounts.amount("£3.40", hidden: false), "£3.40")
        XCTAssertEqual(DiscreetAmounts.amount("£3.40", hidden: true), "••••")
    }

    func testVoiceOverSaysHiddenAmount() {
        XCTAssertEqual(DiscreetAmounts.spokenAmount("£3.40", hidden: false), "£3.40")
        XCTAssertEqual(DiscreetAmounts.spokenAmount("£3.40", hidden: true), "Hidden amount")
        XCTAssertEqual(DiscreetAmounts.spoken("Yesterday ••••"), "Yesterday hidden amount")
        XCTAssertEqual(DiscreetAmounts.spoken("Yesterday £3.40"), "Yesterday £3.40", "Nothing hidden, nothing changed")
    }

    func testAmountsInsideALineAreMasked() {
        XCTAssertEqual(DiscreetAmounts.masked("£120.00 left of £1,400.00 in budgets this month"),
                       "•••• left of •••• in budgets this month")
        XCTAssertEqual(DiscreetAmounts.masked("Biggest: Tesco (£42.10)"), "Biggest: Tesco (••••)")
        XCTAssertEqual(DiscreetAmounts.masked("-£3.40 and +£12"), "•••• and ••••")
        XCTAssertEqual(DiscreetAmounts.masked("€15.00, US$5.00 and $7"), "••••, •••• and ••••")
        // Currencies en_GB writes with their code (a balance in Swiss francs or złoty).
        for code in ["CHF", "PLN", "SEK", "JPY"] {
            let line = "About \(MoneyFormatting.string(minorUnits: 123_456, currencyCode: code)) a day"
            XCTAssertEqual(DiscreetAmounts.masked(line), "About •••• a day", line)
        }
        XCTAssertEqual(DiscreetAmounts.masked("12% more than the same days last month"),
                       "12% more than the same days last month", "Percentages and counts stay")
        XCTAssertEqual(DiscreetAmounts.masked("3 payments on Tuesday"), "3 payments on Tuesday")
    }

    func testAHiddenLineIsReadWithHiddenAmounts() {
        XCTAssertEqual(DiscreetAmounts.spokenLine("£80.00 of £200.00, £120.00 left", hidden: true),
                       "hidden amount of hidden amount, hidden amount left")
        XCTAssertEqual(DiscreetAmounts.spokenLine("£80.00 of £200.00", hidden: false), "£80.00 of £200.00")
    }
}
