@testable import SharedModels
import XCTest

final class HistoryCustomRangesTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func tx(_ id: String, _ pence: Int, on day: Date, direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop \(id)", rawDescription: "SHOP", amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: .shopping,
                        timestamp: day, hasTime: true, isPending: false)
    }

    // MARK: Amounts

    func testTypedAmountsBecomePence() {
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "12"), 1_200)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "12.5"), 1_250)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: " £12.99 "), 1_299)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "1,200"), 120_000)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "0.07"), 7)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "5."), 500)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "0"), 0)
        // A decimal comma, as the number pad types it in some regions.
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "12,50"), 1_250)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "3,5"), 350)
        XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: "1,200.50"), 120_050)
        for text in ["", "abc", "-5", "1.234", "12 50", ".5", "99999999999"] {
            XCTAssertNil(HistoryCustomAmountRange.amountMinor(from: text), text)
        }
    }

    func testBothEndsOfAnAmountRangeAreIncluded() throws {
        let range = try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: 1_000, maximumMinor: 5_000))
        XCTAssertFalse(range.contains(amountMinor: 999))
        XCTAssertTrue(range.contains(amountMinor: 1_000))
        XCTAssertTrue(range.contains(amountMinor: 5_000))
        XCTAssertFalse(range.contains(amountMinor: 5_001))
    }

    func testAnEndCanBeLeftOpen() throws {
        let atLeast = try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: 2_000, maximumMinor: nil))
        XCTAssertTrue(atLeast.contains(amountMinor: 9_999_999))
        XCTAssertFalse(atLeast.contains(amountMinor: 1_999))
        let atMost = try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: nil, maximumMinor: 2_000))
        XCTAssertTrue(atMost.contains(amountMinor: 0))
        XCTAssertFalse(atMost.contains(amountMinor: 2_001))
        XCTAssertNil(HistoryCustomAmountRange(minimumMinor: nil, maximumMinor: nil))
    }

    func testEndsTheWrongWayRoundAreSwapped() throws {
        let range = try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: 5_000, maximumMinor: 1_000))
        XCTAssertEqual(range.minimumMinor, 1_000)
        XCTAssertEqual(range.maximumMinor, 5_000)
    }

    func testTheTwoFieldsAreReadTogether() throws {
        XCTAssertEqual(HistoryCustomAmountRange.parse(minimum: "", maximum: "  "), .empty)
        XCTAssertEqual(HistoryCustomAmountRange.parse(minimum: "ten", maximum: "20"), .invalid)
        XCTAssertEqual(HistoryCustomAmountRange.parse(minimum: "10", maximum: "2o"), .invalid)
        XCTAssertEqual(HistoryCustomAmountRange.parse(minimum: "10", maximum: "25.50"),
                       .range(try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: 1_000, maximumMinor: 2_550))))
        XCTAssertEqual(HistoryCustomAmountRange.parse(minimum: "", maximum: "£30"),
                       .range(try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: nil, maximumMinor: 3_000))))
    }

    func testAmountRangesNameThemselves() throws {
        func name(_ lower: Int?, _ upper: Int?) throws -> String {
            try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: lower, maximumMinor: upper)).displayName
        }
        XCTAssertEqual(try name(1_000, 5_000), "£10 to £50")
        XCTAssertEqual(try name(1_250, nil), "£12.50 or more")
        XCTAssertEqual(try name(nil, 505), "Up to £5.05")
        XCTAssertEqual(try name(799, 799), "Exactly £7.99")
        XCTAssertEqual(HistoryCustomAmountRange.fieldText(1_000), "10")
        XCTAssertEqual(HistoryCustomAmountRange.fieldText(1_205), "12.05")
        XCTAssertEqual(HistoryCustomAmountRange.fieldText(nil), "")
        // What a field shows reads back as the same amount.
        for pence in [0, 5, 99, 100, 1_205, 250_000] {
            XCTAssertEqual(HistoryCustomAmountRange.amountMinor(from: HistoryCustomAmountRange.fieldText(pence)), pence)
        }
    }

    // MARK: Dates

    func testADateRangeCoversWholeDays() {
        let range = HistoryCustomDateRange(from: date(2023, 3, 3, hour: 17), to: date(2023, 3, 9, hour: 8))
        XCTAssertFalse(range.contains(date(2023, 3, 2, hour: 23, minute: 59), calendar: calendar))
        XCTAssertTrue(range.contains(date(2023, 3, 3, hour: 0), calendar: calendar))
        XCTAssertTrue(range.contains(date(2023, 3, 9, hour: 23, minute: 59), calendar: calendar))
        XCTAssertFalse(range.contains(date(2023, 3, 10, hour: 0), calendar: calendar))
    }

    func testOneDayAndSwappedDays() {
        let day = HistoryCustomDateRange(from: date(2023, 3, 3, hour: 9), to: date(2023, 3, 3, hour: 9))
        XCTAssertTrue(day.contains(date(2023, 3, 3, hour: 22), calendar: calendar))
        XCTAssertFalse(day.contains(date(2023, 3, 4, hour: 0), calendar: calendar))

        let swapped = HistoryCustomDateRange(from: date(2023, 3, 9), to: date(2023, 3, 3))
        XCTAssertEqual(swapped, HistoryCustomDateRange(from: date(2023, 3, 3), to: date(2023, 3, 9)))
    }

    func testADayTheClocksChangeIsStillOneDay() {
        // Clocks went forward on 26 March 2023 in London: that day has 23 hours.
        let range = HistoryCustomDateRange(from: date(2023, 3, 26), to: date(2023, 3, 26))
        let interval = range.interval(calendar: calendar)
        XCTAssertEqual(interval.duration, 23 * 3_600)
        XCTAssertTrue(range.contains(date(2023, 3, 26, hour: 23, minute: 30), calendar: calendar))
        XCTAssertFalse(range.contains(date(2023, 3, 27, hour: 0), calendar: calendar))
    }

    func testDateRangesNameThemselves() {
        func name(_ start: Date, _ end: Date) -> String {
            HistoryCustomDateRange(from: start, to: end).displayName(calendar: calendar)
        }
        XCTAssertEqual(name(date(2023, 3, 3), date(2023, 3, 3)), "3 Mar 2023")
        XCTAssertEqual(name(date(2023, 3, 3), date(2023, 3, 9)), "3 to 9 Mar 2023")
        XCTAssertEqual(name(date(2023, 3, 3), date(2023, 4, 9)), "3 Mar to 9 Apr 2023")
        XCTAssertEqual(name(date(2022, 12, 20), date(2023, 1, 4)), "20 Dec 2022 to 4 Jan 2023")
    }

    // MARK: Together

    func testEveryCustomRangeThatIsSetMustPass() throws {
        let transactions = [
            tx("1", 500, on: date(2023, 3, 3)),
            tx("2", 2_000, on: date(2023, 3, 4)),
            tx("3", 2_000, on: date(2023, 4, 1)),
            tx("4", 3_000, on: date(2023, 3, 5), direction: .credit),
        ]
        var filter = HistoryCustomFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.apply(to: transactions, calendar: calendar).map(\.id), ["1", "2", "3", "4"])

        filter.amount = try XCTUnwrap(HistoryCustomAmountRange(minimumMinor: 1_500, maximumMinor: nil))
        XCTAssertEqual(filter.activeCount, 1)
        XCTAssertEqual(filter.apply(to: transactions, calendar: calendar).map(\.id), ["2", "3", "4"], "Money in counts by its size")

        filter.dates = HistoryCustomDateRange(from: date(2023, 3, 1), to: date(2023, 3, 31))
        XCTAssertEqual(filter.activeCount, 2)
        XCTAssertEqual(filter.apply(to: transactions, calendar: calendar).map(\.id), ["2", "4"])

        filter.amount = nil
        XCTAssertEqual(filter.apply(to: transactions, calendar: calendar).map(\.id), ["1", "2", "4"])
    }
}
