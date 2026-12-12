@testable import SharedModels
import XCTest

final class MonthlyRecapTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ pence: Int, _ at: Date, _ category: SpendCategory = .groceries,
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: "Shop", rawDescription: "Shop", amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    /// April 2024 (30 days).
    private var april: DateInterval { SpendingInsights.month(containing: date(4, 15), calendar: calendar) }

    private func recap(_ transactions: [BankTransaction], budgets: [SpendCategory: Int] = [:],
                       first: Date? = nil) -> MonthlyRecap? {
        MonthlyRecap.make(from: transactions, budgets: budgets, month: april, firstTransaction: first, calendar: calendar)
    }

    // MARK: Total

    func testNilWithoutSpendingInTheMonth() {
        XCTAssertNil(recap([]))
        XCTAssertNil(recap([tx(500, date(3, 20)), tx(500, date(5, 1))]), "Other months don't count")
        XCTAssertNil(recap([tx(500, date(4, 2)), tx(500, date(4, 3), direction: .credit)]), "Refunded in full")
        XCTAssertNil(recap([tx(500, date(4, 2), .transfer), tx(900, date(4, 3), excluded: true)]))
    }

    func testTotalFollowsTheSpendingRules() {
        let result = recap([
            tx(2_000, date(4, 2)), tx(1_000, date(4, 9), .coffee),
            tx(500, date(4, 10), direction: .credit),      // a refund
            tx(9_000, date(4, 11), .transfer),             // not spending
            tx(4_000, date(4, 12), excluded: true),        // left out by the user
            tx(7_000, date(5, 1, 0)),                      // already May
        ])
        XCTAssertEqual(result?.totalMinor, 2_500)
        XCTAssertEqual(result?.month, april)
    }

    func testComparesWithTheMonthBeforeWhenItIsKnown() {
        let result = recap([tx(3_000, date(3, 3)), tx(1_000, date(3, 20)), tx(2_500, date(4, 2))])
        XCTAssertEqual(result?.previousTotalMinor, 4_000)
        XCTAssertEqual(result?.changeFromPreviousMinor, -1_500)
    }

    func testAnEmptyButKnownMonthBeforeIsZeroNotUnknown() {
        let result = recap([tx(2_500, date(4, 2))], first: date(1, 10))
        XCTAssertEqual(result?.previousTotalMinor, 0)
        XCTAssertEqual(result?.changeFromPreviousMinor, 2_500)
    }

    func testNoComparisonWhenTheMonthBeforeIsMostlyMissing() {
        // History starts on 20 March: the March figure would be a third of a month.
        let result = recap([tx(3_000, date(3, 20)), tx(2_500, date(4, 2))])
        XCTAssertNil(result?.previousTotalMinor)
        XCTAssertNil(result?.changeFromPreviousMinor)
        XCTAssertNil(result?.biggestChange)
        XCTAssertEqual(result?.pages.contains(.biggestChange), false)
    }

    func testAFirstTransactionInTheFirstWeekStillCountsAsAKnownMonth() {
        XCTAssertNotNil(recap([tx(3_000, date(3, 7)), tx(2_500, date(4, 2))])?.previousTotalMinor)
        XCTAssertNil(recap([tx(3_000, date(3, 8)), tx(2_500, date(4, 2))])?.previousTotalMinor)
    }

    // MARK: Top category

    func testTopCategoryAndItsShare() {
        let result = recap([tx(3_000, date(4, 2)), tx(500, date(4, 3)), tx(1_500, date(4, 4), .coffee)])
        XCTAssertEqual(result?.topCategory, CategorySpend(category: .groceries, amountMinor: 3_500))
        XCTAssertEqual(result?.topCategoryShare ?? 0, 0.7, accuracy: 0.0001)
    }

    // MARK: Best day

    func testBestDayIsTheLightestDayWithSpending() {
        let result = recap([tx(3_000, date(4, 2)), tx(400, date(4, 9)), tx(100, date(4, 9)), tx(900, date(4, 20))])
        XCTAssertEqual(result?.bestDay, DailySpend(day: calendar.startOfDay(for: date(4, 9)), amountMinor: 500))
    }

    func testBestDayNeedsTwoSpendingDaysAndTakesTheEarliestOnATie() {
        XCTAssertNil(recap([tx(3_000, date(4, 2)), tx(400, date(4, 2))])?.bestDay)
        let tie = recap([tx(700, date(4, 12)), tx(700, date(4, 5)), tx(900, date(4, 20))])
        XCTAssertEqual(tie?.bestDay?.day, calendar.startOfDay(for: date(4, 5)))
    }

    func testNoSpendDaysCountOnlyFromTheFirstTransaction() {
        // History starts on 11 April: 20 days counted, two of them with spending.
        XCTAssertEqual(recap([tx(700, date(4, 11)), tx(900, date(4, 20))])?.noSpendDays, 18)
        // With earlier history every April day counts.
        XCTAssertEqual(recap([tx(700, date(4, 11)), tx(900, date(4, 20))], first: date(1, 1))?.noSpendDays, 28)
    }

    // MARK: Streak

    func testWithoutBudgetsTheStreakIsTheLongestNoSpendRun() {
        // Spending on the 1st, 5th and 12th: the 13th to the 30th is 18 days.
        let result = recap([tx(700, date(4, 1)), tx(700, date(4, 5)), tx(900, date(4, 12))])
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .noSpend, days: 18))
    }

    func testNoStreakWhenEveryRunIsShorterThanTwoDays() {
        let everyOtherDay = stride(from: 1, through: 29, by: 2).map { tx(700, date(4, $0)) } + [tx(700, date(4, 30))]
        let result = recap(everyOtherDay)
        XCTAssertNil(result?.streak)
        XCTAssertEqual(result?.pages.contains(.streak), false)
    }

    func testWithBudgetsTheStreakIsDaysWithinTheDailyAllowance() {
        // £300 over 30 days is £10 a day. The 1st to the 9th stay within it; the 10th takes £200,
        // which leaves the rest of the month a smaller allowance that the 20th breaks again.
        var transactions = (1...9).map { tx(500, date(4, $0)) }
        transactions.append(tx(20_000, date(4, 10)))
        transactions.append(tx(2_000, date(4, 20)))
        let result = recap(transactions, budgets: [.groceries: 30_000])
        // 11th to 19th is 9 days, 21st to 30th is 10 days.
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .withinAllowance, days: 10))
    }

    func testUnbudgetedSpendingDoesNotBreakAnAllowanceStreak() {
        let transactions = (1...30).map { tx(5_000, date(4, $0), .shopping) } + [tx(100, date(4, 1))]
        let result = recap(transactions, budgets: [.groceries: 30_000])
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .withinAllowance, days: 30))
    }

    func testADayWithNothingSpentIsWithinAnAllowanceOfNothing() {
        // Everything went on the 1st, so no allowance is left; days with nothing spent still hold.
        let result = recap([tx(40_000, date(4, 1))], budgets: [.groceries: 30_000])
        XCTAssertEqual(result?.streak, MonthlyRecap.Streak(kind: .withinAllowance, days: 29))
    }

    func testNoStreakWhenEveryDayGoesOverTheAllowance() {
        let transactions = (1...30).map { tx(40_000, date(4, $0)) }
        XCTAssertNil(recap(transactions, budgets: [.groceries: 30_000])?.streak)
    }

    // MARK: Biggest change

    func testBiggestChangeCanBeADrop() {
        let result = recap([
            tx(10_000, date(3, 3)), tx(2_000, date(3, 4), .coffee),
            tx(4_000, date(4, 3)), tx(3_500, date(4, 4), .coffee),
        ])
        XCTAssertEqual(result?.biggestChange, CategoryChange(category: .groceries, currentMinor: 4_000, previousMinor: 10_000))
    }

    func testBiggestChangeCountsCategoriesThatAppearedOrVanished() {
        let appeared = recap([tx(1_000, date(3, 3)), tx(1_000, date(4, 3)), tx(8_000, date(4, 4), .travel)])
        XCTAssertEqual(appeared?.biggestChange, CategoryChange(category: .travel, currentMinor: 8_000, previousMinor: 0))
        let vanished = recap([tx(1_000, date(3, 3)), tx(8_000, date(3, 4), .travel), tx(1_000, date(4, 3))])
        XCTAssertEqual(vanished?.biggestChange, CategoryChange(category: .travel, currentMinor: 0, previousMinor: 8_000))
    }

    func testNoBiggestChangeUnderAPoundAndTiesGoByName() {
        XCTAssertNil(recap([tx(1_000, date(3, 3)), tx(1_099, date(4, 3))])?.biggestChange)
        let tie = recap([
            tx(1_000, date(3, 3)), tx(1_000, date(3, 3), .coffee),
            tx(1_500, date(4, 3)), tx(500, date(4, 3), .coffee),
        ])
        XCTAssertEqual(tie?.biggestChange?.category, .coffee)
    }

    // MARK: Pages

    func testPagesListOnlyWhatThereIsToSay() {
        XCTAssertEqual(recap([tx(700, date(4, 30))])?.pages, [.total, .topCategory])
        let full = recap([tx(3_000, date(3, 3)), tx(700, date(4, 1)), tx(900, date(4, 12))], budgets: [.groceries: 30_000])
        XCTAssertEqual(full?.pages, MonthlyRecap.Page.allCases)
    }

    // MARK: Offer

    func testRecapMonthIsTheLastFinishedMonth() {
        XCTAssertEqual(MonthlyRecapOffer.recapMonth(now: date(5, 1, 0), calendar: calendar), april)
        XCTAssertEqual(MonthlyRecapOffer.recapMonth(now: date(5, 31, 23), calendar: calendar), april)
        let january = calendar.date(from: DateComponents(year: 2025, month: 1, day: 3))!
        XCTAssertEqual(MonthlyRecapOffer.key(for: MonthlyRecapOffer.recapMonth(now: january, calendar: calendar), calendar: calendar),
                       "2024-12")
        XCTAssertEqual(MonthlyRecapOffer.key(for: april, calendar: calendar), "2024-04")
    }

    func testBannerShowsFromTheFirstToTheSeventh() {
        XCTAssertTrue(MonthlyRecapOffer.showsBanner(now: date(5, 1, 0), dismissedKey: nil, calendar: calendar))
        XCTAssertTrue(MonthlyRecapOffer.showsBanner(now: date(5, 7, 23), dismissedKey: nil, calendar: calendar))
        XCTAssertFalse(MonthlyRecapOffer.showsBanner(now: date(5, 8, 0), dismissedKey: nil, calendar: calendar))
        XCTAssertFalse(MonthlyRecapOffer.showsBanner(now: date(4, 30, 23), dismissedKey: nil, calendar: calendar))
    }

    func testADismissedBannerStaysAwayUntilTheNextMonth() {
        XCTAssertFalse(MonthlyRecapOffer.showsBanner(now: date(5, 3), dismissedKey: "2024-04", calendar: calendar))
        XCTAssertTrue(MonthlyRecapOffer.showsBanner(now: date(6, 3), dismissedKey: "2024-04", calendar: calendar))
    }
}
