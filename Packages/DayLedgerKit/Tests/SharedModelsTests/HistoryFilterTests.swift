@testable import SharedModels
import XCTest

final class HistoryFilterTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// Wednesday 15 March 2023, mid-afternoon.
    private var now: Date { date(2023, 3, 15, hour: 15) }

    private func tx(_ id: String, _ pence: Int, _ category: SpendCategory = .shopping, on day: Date? = nil,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "Shop \(id)", rawDescription: "SHOP", amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category,
                        timestamp: day ?? now, hasTime: true, isPending: false)
    }

    // MARK: Amount bands

    func testEveryAmountIsInExactlyOneBand() {
        for pence in [0, 1, 999, 1_000, 1_001, 4_999, 5_000, 9_999, 10_000, 10_001, 250_000] {
            let bands = HistoryAmountRange.allCases.filter { $0.contains(amountMinor: pence) }
            XCTAssertEqual(bands.count, 1, "\(pence)p was in \(bands)")
        }
    }

    func testBandEdgesBelongToTheHigherBand() {
        XCTAssertTrue(HistoryAmountRange.under10.contains(amountMinor: 999))
        XCTAssertFalse(HistoryAmountRange.under10.contains(amountMinor: 1_000))
        XCTAssertTrue(HistoryAmountRange.from10To50.contains(amountMinor: 1_000))
        XCTAssertTrue(HistoryAmountRange.from50To100.contains(amountMinor: 5_000))
        XCTAssertFalse(HistoryAmountRange.from50To100.contains(amountMinor: 10_000))
        XCTAssertTrue(HistoryAmountRange.over100.contains(amountMinor: 10_000))
        XCTAssertNil(HistoryAmountRange.over100.upperBoundMinor)
    }

    func testAmountBandCountsMoneyInAndOutAlike() {
        let filter = HistoryFilter(amount: .over100)
        XCTAssertTrue(filter.matches(tx("pay", 200_000, .income, direction: .credit), now: now, calendar: calendar))
        XCTAssertTrue(filter.matches(tx("sofa", 45_000), now: now, calendar: calendar))
        XCTAssertFalse(filter.matches(tx("lunch", 850), now: now, calendar: calendar))
    }

    // MARK: Periods

    func testLast7DaysIsTodayAndTheSixDaysBefore() {
        let interval = HistoryDateRange.last7Days.interval(now: now, calendar: calendar)
        XCTAssertEqual(interval.start, date(2023, 3, 9, hour: 0))
        XCTAssertEqual(interval.end, date(2023, 3, 16, hour: 0))
        XCTAssertTrue(HistoryDateRange.last7Days.contains(date(2023, 3, 9, hour: 0), now: now, calendar: calendar))
        XCTAssertFalse(HistoryDateRange.last7Days.contains(date(2023, 3, 8, hour: 23), now: now, calendar: calendar))
        XCTAssertTrue(HistoryDateRange.last7Days.contains(date(2023, 3, 15, hour: 23), now: now, calendar: calendar),
                      "Later today still counts")
    }

    func testLast90DaysStartsEightyNineDaysBeforeToday() {
        let interval = HistoryDateRange.last90Days.interval(now: now, calendar: calendar)
        XCTAssertEqual(interval.start, date(2022, 12, 16, hour: 0))
        XCTAssertEqual(interval.end, date(2023, 3, 16, hour: 0))
    }

    func testThisMonthAndLastMonthDoNotOverlap() {
        let this = HistoryDateRange.thisMonth.interval(now: now, calendar: calendar)
        let last = HistoryDateRange.lastMonth.interval(now: now, calendar: calendar)
        XCTAssertEqual(this.start, date(2023, 3, 1, hour: 0))
        XCTAssertEqual(last.start, date(2023, 2, 1, hour: 0))
        XCTAssertEqual(last.end, this.start)
        XCTAssertTrue(HistoryDateRange.lastMonth.contains(date(2023, 2, 28, hour: 23), now: now, calendar: calendar))
        XCTAssertFalse(HistoryDateRange.lastMonth.contains(date(2023, 3, 1, hour: 0), now: now, calendar: calendar))
        XCTAssertTrue(HistoryDateRange.thisMonth.contains(date(2023, 3, 1, hour: 0), now: now, calendar: calendar))
    }

    func testLastMonthInJanuaryIsDecemberOfTheYearBefore() {
        let january = date(2023, 1, 10)
        let interval = HistoryDateRange.lastMonth.interval(now: january, calendar: calendar)
        XCTAssertEqual(interval.start, date(2022, 12, 1, hour: 0))
        XCTAssertEqual(interval.end, date(2023, 1, 1, hour: 0))
    }

    func testLastMonthCoversTheWholeOfAShortFebruaryFromTheEndOfMarch() {
        let interval = HistoryDateRange.lastMonth.interval(now: date(2023, 3, 31), calendar: calendar)
        XCTAssertEqual(interval.start, date(2023, 2, 1, hour: 0))
        XCTAssertEqual(interval.end, date(2023, 3, 1, hour: 0))
    }

    func testThisYearStartsOnNewYearsDay() {
        let interval = HistoryDateRange.thisYear.interval(now: now, calendar: calendar)
        XCTAssertEqual(interval.start, date(2023, 1, 1, hour: 0))
        XCTAssertFalse(HistoryDateRange.thisYear.contains(date(2022, 12, 31, hour: 23), now: now, calendar: calendar))
    }

    func testPeriodsFollowTheClocksChanging() {
        // Clocks went forward on 26 March 2023, so that day was 23 hours long.
        let afterChange = date(2023, 3, 28)
        let interval = HistoryDateRange.last7Days.interval(now: afterChange, calendar: calendar)
        XCTAssertEqual(interval.start, date(2023, 3, 22, hour: 0))
        XCTAssertEqual(interval.end, date(2023, 3, 29, hour: 0))
    }

    // MARK: Chips together

    func testNoChipsLetsEverythingThroughInOrder() {
        let all = [tx("1", 100), tx("2", 20_000, .groceries, on: date(2020, 1, 1))]
        let filter = HistoryFilter()
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.activeCount, 0)
        XCTAssertEqual(filter.apply(to: all, now: now, calendar: calendar), all)
    }

    func testATransactionMustPassEveryChip() {
        let all = [
            tx("coffee-today", 340, .coffee),
            tx("coffee-big", 1_200, .coffee, on: date(2023, 3, 14)),
            tx("coffee-old", 320, .coffee, on: date(2023, 1, 20)),
            tx("groceries", 450, .groceries, on: date(2023, 3, 13)),
        ]
        var filter = HistoryFilter(category: .coffee)
        XCTAssertEqual(filter.apply(to: all, now: now, calendar: calendar).map(\.id), ["coffee-today", "coffee-big", "coffee-old"])

        filter.amount = .under10
        XCTAssertEqual(filter.apply(to: all, now: now, calendar: calendar).map(\.id), ["coffee-today", "coffee-old"])

        filter.dates = .last7Days
        XCTAssertEqual(filter.apply(to: all, now: now, calendar: calendar).map(\.id), ["coffee-today"])
        XCTAssertEqual(filter.activeCount, 3)
        XCTAssertTrue(filter.isActive)

        filter.category = nil
        XCTAssertEqual(filter.apply(to: all, now: now, calendar: calendar).map(\.id), ["coffee-today", "groceries"])
    }

    func testTheCategoryChipUsesTheCategoryTheUserChose() {
        var moved = tx("1", 500, .shopping)
        moved.userCategory = .groceries
        moved.category = .groceries
        XCTAssertTrue(HistoryFilter(category: .groceries).matches(moved, now: now, calendar: calendar))
        XCTAssertFalse(HistoryFilter(category: .shopping).matches(moved, now: now, calendar: calendar))
    }

    func testEveryChipHasAName() {
        XCTAssertEqual(Set(HistoryAmountRange.allCases.map(\.displayName)).count, HistoryAmountRange.allCases.count)
        XCTAssertEqual(Set(HistoryDateRange.allCases.map(\.displayName)).count, HistoryDateRange.allCases.count)
    }

    // MARK: Recent searches

    func testNewestSearchComesFirst() {
        var recent = RecentSearches()
        XCTAssertTrue(recent.isEmpty)
        recent.add("tesco")
        recent.add("coffee")
        XCTAssertEqual(recent.terms, ["coffee", "tesco"])
        XCTAssertFalse(recent.isEmpty)
    }

    func testSearchingAgainMovesItUpInsteadOfRepeatingIt() {
        var recent = RecentSearches()
        recent.add("Café")
        recent.add("tesco")
        recent.add("  cafe ")
        XCTAssertEqual(recent.terms, ["cafe", "tesco"], "Case, accents and spaces around it don't make a new search")
    }

    func testBlankSearchesAreNotKept() {
        var recent = RecentSearches()
        recent.add("")
        recent.add("   \n")
        XCTAssertTrue(recent.isEmpty)
    }

    func testOnlyTheNewestFewAreKept() {
        var recent = RecentSearches()
        for number in 1...(RecentSearches.limit + 3) { recent.add("search \(number)") }
        XCTAssertEqual(recent.terms.count, RecentSearches.limit)
        XCTAssertEqual(recent.terms.first, "search \(RecentSearches.limit + 3)")
        XCTAssertEqual(recent.terms.last, "search 4")
    }

    func testRemovingOneOrAll() {
        var recent = RecentSearches(["coffee", "tesco", ">50"])
        recent.remove("TESCO")
        XCTAssertEqual(recent.terms, ["coffee", ">50"])
        recent.removeAll()
        XCTAssertTrue(recent.isEmpty)
    }

    func testAStoredListIsCleanedUpAndKeepsItsOrder() {
        let stored = ["coffee", " ", "Coffee", "tesco"] + (1...10).map { "old \($0)" }
        let recent = RecentSearches(stored)
        XCTAssertEqual(recent.terms.count, RecentSearches.limit)
        XCTAssertEqual(Array(recent.terms.prefix(3)), ["coffee", "tesco", "old 1"])
    }
}
