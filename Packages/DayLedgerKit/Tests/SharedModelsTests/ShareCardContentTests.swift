@testable import SharedModels
import XCTest

final class ShareCardContentTests: XCTestCase {
    private let month = DateInterval(start: Date(timeIntervalSince1970: 1_711_929_600), duration: 30 * 86_400)
    private let day = Date(timeIntervalSince1970: 1_712_534_400)

    private func recap(previous: Int? = 40_000) -> MonthlyRecap {
        MonthlyRecap(month: month, totalMinor: 35_000, previousTotalMinor: previous,
                     topCategory: CategorySpend(category: .groceries, amountMinor: 11_667),
                     bestDay: DailySpend(day: day, amountMinor: 340), noSpendDays: 4,
                     streak: .init(kind: .withinAllowance, days: 9),
                     biggestChange: CategoryChange(category: .eatingOut, currentMinor: 6_000, previousMinor: 8_000))
    }

    // MARK: Recap

    func testEachRecapScreenKeepsOnlyPercentagesCountsAndDays() {
        let recap = recap()
        XCTAssertEqual(ShareCardContent.recap(recap, page: .total, isSampleData: false),
                       .monthTotal(month: month, changePercent: -13, noSpendDays: 4))
        XCTAssertEqual(ShareCardContent.recap(recap, page: .topCategory, isSampleData: false),
                       .topCategory(month: month, category: .groceries, sharePercent: 33))
        XCTAssertEqual(ShareCardContent.recap(recap, page: .bestDay, isSampleData: false),
                       .bestDay(month: month, day: day, noSpendDays: 4))
        XCTAssertEqual(ShareCardContent.recap(recap, page: .streak, isSampleData: false),
                       .monthStreak(month: month, kind: .withinAllowance, days: 9))
        XCTAssertEqual(ShareCardContent.recap(recap, page: .biggestChange, isSampleData: false),
                       .biggestChange(month: month, category: .eatingOut, changePercent: -25))
    }

    func testNoAmountEndsUpInACard() {
        // Every value a card holds, written out: none of the recap's amounts may appear.
        let recap = recap()
        let amounts = ["35000", "40000", "11667", "340", "6000", "8000", "350", "400"]
        for page in MonthlyRecap.Page.allCases {
            let card = ShareCardContent.recap(recap, page: page, isSampleData: false)
            let written = String(describing: card)
            for amount in amounts {
                XCTAssertFalse(written.contains("\(amount),") || written.contains("\(amount))"),
                               "\(page) card holds \(amount): \(written)")
            }
        }
    }

    func testTotalWithoutAMonthBeforeHasNoChange() {
        XCTAssertEqual(ShareCardContent.recap(recap(previous: nil), page: .total, isSampleData: false),
                       .monthTotal(month: month, changePercent: nil, noSpendDays: 4))
        XCTAssertEqual(ShareCardContent.recap(recap(previous: 0), page: .total, isSampleData: false),
                       .monthTotal(month: month, changePercent: nil, noSpendDays: 4), "No percentage of nothing")
    }

    func testBiggestChangeFromNothingHasNoPercentage() {
        var recap = recap()
        recap.biggestChange = CategoryChange(category: .coffee, currentMinor: 2_000, previousMinor: 0)
        XCTAssertEqual(ShareCardContent.recap(recap, page: .biggestChange, isSampleData: false),
                       .biggestChange(month: month, category: .coffee, changePercent: nil))
        recap.biggestChange = CategoryChange(category: .coffee, currentMinor: 0, previousMinor: 2_000)
        XCTAssertEqual(ShareCardContent.recap(recap, page: .biggestChange, isSampleData: false),
                       .biggestChange(month: month, category: .coffee, changePercent: -100))
    }

    func testMissingScreensHaveNoCard() {
        let bare = MonthlyRecap(month: month, totalMinor: 1_000)
        for page in [MonthlyRecap.Page.topCategory, .bestDay, .streak, .biggestChange] {
            XCTAssertNil(ShareCardContent.recap(bare, page: page, isSampleData: false), "\(page)")
        }
        XCTAssertNotNil(ShareCardContent.recap(bare, page: .total, isSampleData: false))
    }

    func testSampleDataIsNeverShared() {
        for page in MonthlyRecap.Page.allCases {
            XCTAssertNil(ShareCardContent.recap(recap(), page: page, isSampleData: true), "\(page)")
        }
        XCTAssertNil(ShareCardContent.streak(StreakMilestones(currentDays: 8, bestDays: 8, isTodaySafe: true),
                                             isSampleData: true))
    }

    func testCardsKnowTheirMonth() {
        XCTAssertEqual(ShareCardContent.recap(recap(), page: .streak, isSampleData: false)?.month, month)
        XCTAssertNil(ShareCardContent.streak(currentDays: 1, bestDays: 1, badgesEarned: 0, badgeCount: 3).month)
    }

    // MARK: Streak

    func testStreakCardCountsDaysAndBadges() {
        let milestones = StreakMilestones(currentDays: 12, bestDays: 34, isTodaySafe: true)
        XCTAssertEqual(ShareCardContent.streak(milestones, isSampleData: false),
                       .streak(currentDays: 12, bestDays: 34, badgesEarned: 2, badgeCount: 3))
    }

    func testNoStreakCardBeforeAnyRun() {
        XCTAssertNil(ShareCardContent.streak(StreakMilestones(currentDays: 0, bestDays: 0, isTodaySafe: true),
                                             isSampleData: false))
        XCTAssertEqual(ShareCardContent.streak(StreakMilestones(currentDays: 0, bestDays: 5, isTodaySafe: false),
                                               isSampleData: false),
                       .streak(currentDays: 0, bestDays: 5, badgesEarned: 0, badgeCount: 3), "A past best is still worth sharing")
    }

    // MARK: Rounding

    func testPercentRoundsHalfAwayFromZero() {
        XCTAssertEqual(ShareCardContent.percent(1, of: 8), 13)
        XCTAssertEqual(ShareCardContent.percent(-1, of: 8), -13)
        XCTAssertEqual(ShareCardContent.percent(1, of: 3), 33)
        XCTAssertEqual(ShareCardContent.percent(0, of: 5), 0)
    }
}
