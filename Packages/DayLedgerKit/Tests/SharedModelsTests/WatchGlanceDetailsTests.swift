@testable import SharedModels
import XCTest

final class WatchGlanceDetailsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private var base: WatchGlance {
        WatchGlance(day: calendar.startOfDay(for: now), generatedAt: now, spentTodayMinor: 1_000, transactionCount: 2,
                    leftTodayMinor: 0, streak: .init(currentDays: 0, isTodaySafe: false), hasBankConnection: true)
    }

    private func tx(_ id: String, _ merchant: String, _ pence: Int, minutesAgo: Double, _ category: SpendCategory = .coffee,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence, direction: direction,
                        bankCategory: category == .transfer ? "TRANSFER" : "PURCHASE", category: category,
                        timestamp: now.addingTimeInterval(-minutesAgo * 60), hasTime: true, isPending: false)
    }

    func testOverTodaySaysByHowMuch() {
        var glance = base
        XCTAssertEqual(glance.leftText, "Over today's allowance")
        glance.overTodayMinor = 420
        XCTAssertEqual(glance.leftText, "£4.20 over today")
        glance.streak = .init(currentDays: 3, isTodaySafe: true)
        glance.overTodayMinor = nil
        glance.leftTodayMinor = 1_840
        XCTAssertEqual(glance.leftText, "£18.40 left today")
    }

    func testTheSnapshotCarriesHowMuchTodayIsOver() {
        let streak = UnderBudgetStreak(currentDays: 0, bestDays: 4, todayAllowanceMinor: 1_000, todaySpentMinor: 1_420)
        XCTAssertEqual(streak.todayOverMinor, 420)
        XCTAssertEqual(UnderBudgetStreak(currentDays: 1, bestDays: 4, todayAllowanceMinor: 1_000, todaySpentMinor: 300).todayOverMinor, 0)
        XCTAssertEqual(WidgetSnapshot.Streak(streak, day: now).todayOverMinor, 420)
    }

    func testDetailsTakeTheFourMostUsedBudgetsAndTheLastFivePayments() {
        let statuses = [
            BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 15_000),
            BudgetStatus(category: .coffee, limitMinor: 2_000, spentMinor: 2_500),
            BudgetStatus(category: .transport, limitMinor: 10_000, spentMinor: 9_000),
            BudgetStatus(category: .shopping, limitMinor: 10_000, spentMinor: 1_000),
            BudgetStatus(category: .entertainment, limitMinor: 10_000, spentMinor: 5_000),
        ]
        let recent = (0..<7).map { tx("t\($0)", "Shop \($0)", 100 * ($0 + 1), minutesAgo: Double($0) * 10) }
            + [tx("move", "Savings", 50_000, minutesAgo: 1, .transfer)]
        let glance = base.withDetails(budgets: statuses, month: now, recent: recent.shuffled(), hidesMerchants: false,
                                      displayName: { $0 == "Shop 0" ? "Corner shop" : $0 })
        XCTAssertEqual(glance.budgets?.map(\.id), ["coffee", "transport", "entertainment", "groceries"], "Ties go by name")
        XCTAssertEqual(glance.budgets?.first?.isOver, true)
        XCTAssertEqual(glance.recent?.map(\.id), ["t0", "t1", "t2", "t3", "t4"], "Newest first, transfers left out")
        XCTAssertEqual(glance.recent?.first?.merchant, "Corner shop", "Renamed as on the iPhone")
        XCTAssertTrue(glance.hasDetails)
        XCTAssertEqual(glance.budgetText(glance.budgets![0]), "£25.00 of £20.00")
    }

    func testMerchantsAreHiddenWhileFaceIDIsRequired() {
        let glance = base.withDetails(budgets: [], month: nil, recent: [tx("t", "Pret", 450, minutesAgo: 1)], hidesMerchants: true)
        XCTAssertNil(glance.recent?.first?.merchant)
        XCTAssertNil(glance.budgets)
        XCTAssertEqual(glance.paymentAmountText(glance.recent![0]), "£4.50")
    }

    func testANewMonthDropsLastMonthsBudgetsAndANewDayForgetsTheOverspend() {
        var glance = base.withDetails(budgets: [BudgetStatus(category: .coffee, limitMinor: 2_000, spentMinor: 100)],
                                      month: calendar.dateInterval(of: .month, for: now)!.start, recent: [], hidesMerchants: false)
        glance.overTodayMinor = 300
        let tomorrow = glance.displayed(at: now.addingTimeInterval(86_400), calendar: calendar)
        XCTAssertNil(tomorrow.overTodayMinor)
        let nextMonth = glance.displayed(at: calendar.date(byAdding: .month, value: 1, to: now)!, calendar: calendar)
        XCTAssertNil(nextMonth.budgets)
    }

    func testOlderGlancesWithoutTheNewFieldsStillDecode() throws {
        let old = #"{"day":0,"generatedAt":0,"currency":"GBP","spentTodayMinor":100,"transactionCount":1,"hasBankConnection":true}"#
        let glance = try JSONDecoder().decode(WatchGlance.self, from: Data(old.utf8))
        XCTAssertNil(glance.budgets)
        XCTAssertNil(glance.recent)
        XCTAssertFalse(glance.hasDetails)
    }
}
