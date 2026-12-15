@testable import SharedModels
import XCTest

final class YearRecapTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ pence: Int, _ at: Date, _ category: SpendCategory = .groceries, merchant: String = "Shop",
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    private func year(_ year: Int) -> DateInterval {
        calendar.dateInterval(of: .year, for: date(year, 6, 1))!
    }

    private func recap(_ transactions: [BankTransaction], budgets: [SpendCategory: Int] = [:], now: Date = Date.distantFuture,
                       first: Date? = nil) -> YearRecap? {
        YearRecap.make(from: transactions, budgets: budgets, year: year(2025), now: now, firstTransaction: first,
                       calendar: calendar)
    }

    /// One payment on the 5th of every month of 2025 (£10 times the month number).
    private var everyMonth: [BankTransaction] {
        (1...12).map { tx($0 * 1_000, date(2025, $0, 5)) }
    }

    // MARK: Total and history

    func testNilWithoutSpendingOrWithLessThanThreeMonths() {
        XCTAssertNil(recap([]))
        XCTAssertNil(recap([tx(500, date(2024, 12, 20)), tx(500, date(2026, 1, 1, 0))]), "Other years don't count")
        XCTAssertNil(recap([tx(500, date(2025, 10, 15)), tx(500, date(2025, 12, 20))]), "Only two and a half months")
        XCTAssertNotNil(recap([tx(500, date(2025, 9, 30)), tx(500, date(2025, 12, 20))]), "Three months")
        XCTAssertNil(recap(everyMonth, now: date(2025, 3, 5)), "Two months of the year so far")
    }

    func testTotalFollowsTheSpendingRulesAndCountsPayments() {
        let result = recap(everyMonth + [
            tx(500, date(2025, 4, 11), direction: .credit),  // a refund
            tx(9_000, date(2025, 4, 12), .transfer),         // not spending
            tx(4_000, date(2025, 4, 13), excluded: true),    // left out by the user
            tx(7_000, date(2026, 1, 1, 0)),                  // already next year
        ])
        XCTAssertEqual(result?.totalMinor, 78_000 - 500)
        XCTAssertEqual(result?.paymentCount, 12)
        XCTAssertEqual(result?.year, 2025)
        XCTAssertEqual(result?.isWholeYear, true)
        XCTAssertNil(result?.previousTotalMinor, "Nothing from 2024")
        XCTAssertEqual(result?.pages.first, .total)
    }

    func testComparesWithTheSameDatesLastYear() {
        let lastYear = [tx(20_000, date(2024, 1, 3)), tx(5_000, date(2024, 12, 20))]
        let result = recap(everyMonth + lastYear, now: date(2025, 12, 15))
        // 1 January to 15 December 2025 against the same dates of 2024.
        XCTAssertEqual(result?.isWholeYear, false)
        XCTAssertEqual(result?.totalMinor, 78_000)
        XCTAssertEqual(result?.previousTotalMinor, 20_000, "Last year's 20 December is after the stretch")
        XCTAssertEqual(result?.changeFromPreviousMinor, 58_000)
    }

    func testLastYearIsUnknownWhenDayLedgerStartsLaterThanItsFirstWeek() {
        XCTAssertNil(recap(everyMonth + [tx(5_000, date(2024, 1, 20))])?.previousTotalMinor)
        XCTAssertEqual(recap(everyMonth, first: date(2024, 1, 2))?.previousTotalMinor, 0, "Known but empty")
    }

    // MARK: Categories and merchants

    func testTopThreeCategoriesAndMerchants() {
        let result = recap(everyMonth + [
            tx(50_000, date(2025, 5, 1), .eatingOut, merchant: "Pizza Place"),
            tx(30_000, date(2025, 5, 2), .transport, merchant: "Trainline"),
            tx(20_000, date(2025, 5, 3), .coffee, merchant: "Cafe"),
            tx(25_000, date(2025, 5, 4), .coffee, merchant: "CAFE"),
        ])
        XCTAssertEqual(result?.topCategories.map(\.category), [.groceries, .eatingOut, .coffee])
        XCTAssertEqual(result?.topMerchants.map(\.merchant), ["Shop", "Pizza Place", "CAFE"])
        XCTAssertEqual(result?.topMerchants.last?.amountMinor, 45_000, "Cafe and CAFE are one merchant")
        let share = result.map { $0.share(of: $0.topCategories[1]) }
        XCTAssertEqual(share ?? 0, 50_000.0 / 203_000.0, accuracy: 0.0001)
    }

    // MARK: Months

    func testBiggestAndQuietestOfTheFinishedKnownMonths() {
        let result = recap(everyMonth, now: date(2025, 12, 15))
        // December isn't finished on the 15th.
        XCTAssertEqual(result?.biggestMonth, MonthlySpend(month: date(2025, 11, 1, 0), amountMinor: 11_000))
        XCTAssertEqual(result?.quietestMonth, MonthlySpend(month: date(2025, 1, 1, 0), amountMinor: 1_000))

        // A month DayLedger joined halfway through doesn't count as quiet.
        let late = recap(everyMonth.filter { $0.timestamp > date(2025, 6, 10) } + [tx(100, date(2025, 6, 20))])
        XCTAssertEqual(late?.quietestMonth?.month, date(2025, 7, 1, 0))
        XCTAssertEqual(late?.biggestMonth?.month, date(2025, 12, 1, 0))
    }

    // MARK: Days

    func testNoSpendDaysCountFinishedKnownDaysOnly() {
        // Known from 1 October: 92 days to 31 December, 3 of them with spending.
        let result = recap([tx(500, date(2025, 10, 1)), tx(500, date(2025, 11, 1)), tx(500, date(2025, 12, 31))])
        XCTAssertEqual(result?.noSpendDays, 89)

        // On 15 December, today isn't finished: 1 September to 14 December is 105 days, 2 spent.
        let partial = recap([tx(500, date(2025, 9, 1)), tx(500, date(2025, 11, 1))], now: date(2025, 12, 15))
        XCTAssertEqual(partial?.noSpendDays, 103)
    }

    func testStreakWithoutBudgetsIsTheLongestRunWithNothingSpent() {
        let result = recap([tx(500, date(2025, 1, 1)), tx(500, date(2025, 1, 5)), tx(500, date(2025, 4, 10))],
                           now: date(2025, 4, 11))
        // 6 January to 9 April.
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .noSpend, days: 94))
    }

    func testStreakWithBudgetsIsTheLongestRunWithinTheAllowance() {
        // £30 a month on groceries: £1 a day in a 30-day month.
        var transactions = [tx(50, date(2025, 1, 1))]
        // April: £5 on the 10th breaks the run of good days.
        transactions.append(tx(500, date(2025, 4, 10)))
        let result = recap(transactions, budgets: [.groceries: 3_000], now: date(2025, 4, 20))
        XCTAssertEqual(result?.streak?.kind, .withinAllowance)
        // 1 January to 9 April is 99 days within the allowance.
        XCTAssertEqual(result?.streak?.days, 99)
    }

    func testAllowanceStreakCountsKnownDaysBeforeTheYearsFirstPayment() {
        // History from 2024; the first 2025 payment on 20 January; budgets nothing comes near.
        let result = recap([tx(500, date(2024, 12, 1)), tx(100, date(2025, 1, 20))], budgets: [.groceries: 10_000_000])
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .withinAllowance, days: 365))
    }

    // MARK: Offer

    func testOfferWindowRunsFromMidDecemberToMidJanuary() {
        XCTAssertFalse(YearRecapOffer.isInWindow(now: date(2025, 12, 14), calendar: calendar))
        XCTAssertTrue(YearRecapOffer.isInWindow(now: date(2025, 12, 15), calendar: calendar))
        XCTAssertTrue(YearRecapOffer.isInWindow(now: date(2026, 1, 15), calendar: calendar))
        XCTAssertFalse(YearRecapOffer.isInWindow(now: date(2026, 1, 16), calendar: calendar))
        XCTAssertFalse(YearRecapOffer.isInWindow(now: date(2026, 6, 1), calendar: calendar))
    }

    func testTheRecapYearIsLastYearInJanuary() {
        XCTAssertEqual(YearRecapOffer.recapYear(now: date(2025, 12, 20), calendar: calendar), year(2025))
        XCTAssertEqual(YearRecapOffer.recapYear(now: date(2026, 1, 3), calendar: calendar), year(2025))
        XCTAssertEqual(YearRecapOffer.key(for: year(2025), calendar: calendar), "2025")
    }

    func testBannerStaysAwayOnceClosedForThatYear() {
        XCTAssertTrue(YearRecapOffer.showsBanner(now: date(2025, 12, 20), dismissedKey: nil, calendar: calendar))
        XCTAssertTrue(YearRecapOffer.showsBanner(now: date(2025, 12, 20), dismissedKey: "2024", calendar: calendar))
        XCTAssertFalse(YearRecapOffer.showsBanner(now: date(2025, 12, 20), dismissedKey: "2025", calendar: calendar))
        XCTAssertFalse(YearRecapOffer.showsBanner(now: date(2026, 1, 10), dismissedKey: "2025", calendar: calendar),
                       "Closed in December stays closed in January")
        XCTAssertFalse(YearRecapOffer.showsBanner(now: date(2025, 11, 20), dismissedKey: nil, calendar: calendar))
    }

    // MARK: Sharing

    func testShareCardsCarryNoAmountsOrMerchants() throws {
        let result = try XCTUnwrap(recap(everyMonth + [tx(38_500, date(2024, 3, 1)), tx(500, date(2024, 1, 2))]))
        XCTAssertEqual(YearRecapShareContent.page(result, .total, isSampleData: false),
                       .total(year: 2025, changePercent: 100, paymentCount: 12))
        XCTAssertEqual(YearRecapShareContent.page(result, .topCategories, isSampleData: false),
                       .topCategories(year: 2025, categories: [.groceries], sharePercents: [100]))
        XCTAssertEqual(YearRecapShareContent.page(result, .months, isSampleData: false),
                       .months(year: 2025, biggest: date(2025, 12, 1, 0), quietest: date(2025, 1, 1, 0)))
        XCTAssertNil(YearRecapShareContent.page(result, .topMerchants, isSampleData: false), "Merchants are never shared")
        for page in YearRecap.Page.allCases {
            XCTAssertNil(YearRecapShareContent.page(result, page, isSampleData: true), "Sample data is never shared")
        }
    }
}
