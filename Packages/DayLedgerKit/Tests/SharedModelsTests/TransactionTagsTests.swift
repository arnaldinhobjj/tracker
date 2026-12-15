@testable import SharedModels
import XCTest

final class TransactionTagsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private var now: Date { date(2026, 12, 15) }

    private func tx(_ id: String, _ pence: Int, note: String?, on day: Date? = nil,
                    direction: TransactionDirection = .debit, category: SpendCategory = .eatingOut,
                    bankCategory: String = "PURCHASE", excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop \(id)", rawDescription: "SHOP", amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category,
                        timestamp: day ?? now, hasTime: true, isPending: false,
                        note: note, isExcludedFromSpending: excluded)
    }

    private func names(_ note: String?) -> [String] {
        TransactionTags.tags(in: note).map(\.name)
    }

    // MARK: Reading tags

    func testWordsStartingWithAHashAreTags() {
        XCTAssertEqual(names("Dinner with Sam #holiday #work-trip"), ["holiday", "work-trip"])
        XCTAssertEqual(names("#rome2026"), ["rome2026"])
    }

    func testTagsIgnoreCase() {
        XCTAssertEqual(names("#Holiday"), ["holiday"])
        XCTAssertEqual(TransactionTag("#Holiday"), TransactionTag("holiday"))
        XCTAssertEqual(names("#Holiday and #HOLIDAY again"), ["holiday"], "The same tag is listed once")
    }

    func testPunctuationEndsATag() {
        XCTAssertEqual(names("Paid for (#gifts), then #Food."), ["gifts", "food"])
        XCTAssertEqual(names("#a/#b"), ["a", "b"])
        XCTAssertEqual(names("line one\n#second"), ["second"])
    }

    func testTrailingDashesAreDropped() {
        XCTAssertEqual(names("#trip- next"), ["trip"])
        XCTAssertEqual(names("#trip--"), ["trip"])
    }

    func testThingsThatAreNotTags() {
        XCTAssertEqual(names(nil), [])
        XCTAssertEqual(names(""), [])
        XCTAssertEqual(names("no tags here"), [])
        XCTAssertEqual(names("# alone"), [])
        XCTAssertEqual(names("invoice #123"), [], "Digits only are a number, not a tag")
        XCTAssertEqual(names("email a#b"), [], "A # inside a word isn't a tag")
        XCTAssertEqual(names("##double"), [])
        XCTAssertEqual(names("#-dash"), [])
    }

    func testLettersFromOtherAlphabetsAreTagged() {
        XCTAssertEqual(names("#Café #über"), ["café", "über"])
    }

    func testTagNamesAreChecked() {
        XCTAssertNil(TransactionTag(""))
        XCTAssertNil(TransactionTag("#"))
        XCTAssertNil(TransactionTag("two words"))
        XCTAssertNil(TransactionTag("42"))
        XCTAssertEqual(TransactionTag("  #Gym  ")?.displayName, "#gym")
    }

    func testTagsInUseAreListedAToZ() {
        let payments = [
            tx("1", 100, note: "#work lunch"),
            tx("2", 200, note: nil),
            tx("3", 300, note: "#Holiday #work"),
        ]
        XCTAssertEqual(TransactionTags.tagsInUse(payments).map(\.displayName), ["#holiday", "#work"])
    }

    // MARK: Totals

    func testSummariesAddUpThisYearsSpending() {
        let payments = [
            tx("lunch", 1_200, note: "#work"),
            tx("taxi", 800, note: "Taxi #Work #holiday", on: date(2026, 3, 1)),
            tx("refund", 300, note: "#work", direction: .credit),
            tx("pay", 250_000, note: "#work", direction: .credit, category: .income, bankCategory: "CREDIT"),
            tx("lastYear", 5_000, note: "#work", on: date(2025, 12, 31)),
            tx("old", 1_000, note: "#ski", on: date(2024, 2, 1)),
        ]
        let summaries = TransactionTags.summaries(of: payments, now: now, calendar: calendar)
        XCTAssertEqual(summaries.map(\.tag.name), ["holiday", "ski", "work"])
        let work = summaries.first { $0.tag.name == "work" }
        // 12 + 8 - 3 refund; the salary is counted as a payment but isn't spending.
        XCTAssertEqual(work?.spentMinor, 1_700)
        XCTAssertEqual(work?.paymentCount, 4)
        XCTAssertEqual(summaries.first { $0.tag.name == "holiday" }?.spentMinor, 800)
        let ski = summaries.first { $0.tag.name == "ski" }
        XCTAssertEqual(ski?.spentMinor, 0, "Only this year counts")
        XCTAssertEqual(ski?.paymentCount, 0)
    }

    func testPaymentsLeftOutOfSpendingAreCountedButNotAdded() {
        let payments = [tx("gift", 2_000, note: "#gifts", excluded: true), tx("card", 300, note: "#gifts")]
        let gifts = TransactionTags.summaries(of: payments, now: now, calendar: calendar).first
        XCTAssertEqual(gifts?.spentMinor, 300)
        XCTAssertEqual(gifts?.paymentCount, 2)
    }

    // MARK: History filter

    func testTheHistoryFilterKeepsOnlyTaggedPayments() {
        let payments = [
            tx("1", 100, note: "#Holiday"),
            tx("2", 200, note: "holiday"),
            tx("3", 300, note: nil),
            tx("4", 400, note: "#holidays"),
        ]
        let filter = HistoryFilter(tag: TransactionTag("holiday"))
        XCTAssertTrue(filter.isActive)
        XCTAssertEqual(filter.activeCount, 1)
        XCTAssertEqual(filter.apply(to: payments, now: now, calendar: calendar).map(\.id), ["1"])
    }

    func testATagCombinesWithOtherChips() {
        let payments = [tx("small", 500, note: "#work"), tx("big", 15_000, note: "#work")]
        let filter = HistoryFilter(amount: .over100, tag: TransactionTag("work"))
        XCTAssertEqual(filter.activeCount, 2)
        XCTAssertEqual(filter.apply(to: payments, now: now, calendar: calendar).map(\.id), ["big"])
    }
}
