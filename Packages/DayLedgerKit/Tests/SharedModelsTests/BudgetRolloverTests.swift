@testable import SharedModels
import XCTest

final class BudgetRolloverTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .groceries,
                    direction: TransactionDirection = .debit) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: direction,
                        bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true, isPending: false)
    }

    // MARK: Carries

    func testUnderBudgetCarriesTheLeftover() {
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000], enabled: [.groceries],
                                             lastMonth: [tx("1", 15_000, date(11, 10))])
        XCTAssertEqual(carries, [.groceries: 5_000])
        let status = BudgetCalculator.statuses(budgets: [.groceries: 20_000], spending: [], rollover: carries)[0]
        XCTAssertEqual(status.limitMinor, 25_000)
        XCTAssertEqual(status.rolledOverMinor, 5_000)
        XCTAssertEqual(status.setMinor, 20_000)
    }

    func testOverBudgetTakesTheOverspendOff() {
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000], enabled: [.groceries],
                                             lastMonth: [tx("1", 23_000, date(11, 10))])
        XCTAssertEqual(carries, [.groceries: -3_000])
        let status = BudgetCalculator.statuses(budgets: [.groceries: 20_000], spending: [], rollover: carries)[0]
        XCTAssertEqual(status.limitMinor, 17_000)
        XCTAssertEqual(status.rolledOverMinor, -3_000)
    }

    func testLimitNeverGoesBelowZeroAndTheBudgetStays() {
        let carries = BudgetRollover.carries(budgets: [.groceries: 10_000], enabled: [.groceries],
                                             lastMonth: [tx("1", 35_000, date(11, 10))])
        XCTAssertEqual(carries, [.groceries: -25_000])
        let statuses = BudgetCalculator.statuses(budgets: [.groceries: 10_000],
                                                 spending: [CategorySpend(category: .groceries, amountMinor: 500)], rollover: carries)
        XCTAssertEqual(statuses.count, 1, "A budget wiped out by last month's overspend is still a budget")
        XCTAssertEqual(statuses[0].limitMinor, 0)
        XCTAssertEqual(statuses[0].rolledOverMinor, -10_000)
        XCTAssertEqual(statuses[0].level, .over)
        XCTAssertEqual(statuses[0].fraction, .infinity)
        let empty = BudgetCalculator.statuses(budgets: [.groceries: 10_000], spending: [], rollover: carries)[0]
        XCTAssertEqual(empty.level, .onTrack)
        XCTAssertEqual(empty.fraction, 0)
    }

    func testOffCarriesNothing() {
        let lastMonth = [tx("1", 5_000, date(11, 10)), tx("2", 1_000, date(11, 11), .coffee)]
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000, .coffee: 3_000], enabled: [.coffee], lastMonth: lastMonth)
        XCTAssertEqual(carries, [.coffee: 2_000], "Only the budgets with Roll over on")
        XCTAssertEqual(BudgetRollover.carries(budgets: [.groceries: 20_000], enabled: [], lastMonth: lastMonth), [:])
        let status = BudgetCalculator.statuses(budgets: [.groceries: 20_000], spending: [])[0]
        XCTAssertEqual(status.limitMinor, 20_000)
        XCTAssertEqual(status.rolledOverMinor, 0)
    }

    func testMissingLastMonthCarriesNothing() {
        XCTAssertEqual(BudgetRollover.carries(budgets: [.groceries: 20_000], enabled: [.groceries], lastMonth: []), [:],
                       "No transactions last month (a new user) isn't a month of spending nothing")
    }

    func testNothingSpentInTheCategoryCarriesTheWholeBudget() {
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000], enabled: [.groceries],
                                             lastMonth: [tx("1", 4_000, date(11, 3), .coffee)])
        XCTAssertEqual(carries, [.groceries: 20_000])
    }

    func testRefundsBeyondSpendingCountAsNothingSpent() {
        XCTAssertEqual(BudgetRollover.carriedMinor(setMinor: 10_000, lastMonthSpentMinor: -2_000), 10_000)
        XCTAssertEqual(BudgetRollover.carriedMinor(setMinor: 10_000, lastMonthSpentMinor: 10_000), 0)
    }

    func testOnlyOneMonthDeep() {
        // October left £100 and November £50 of a £200 budget: December gets November's £50 only.
        let transactions = [tx("oct", 10_000, date(10, 5)), tx("nov", 15_000, date(11, 5))]
        let december = SpendingInsights.month(containing: date(12, 15), calendar: calendar)
        let defaults = UserDefaults(suiteName: "BudgetRolloverTests.deep")!
        defaults.removePersistentDomain(forName: "BudgetRolloverTests.deep")
        BudgetRollover.register(defaults: defaults)
        BudgetRollover.setEnabled(true, for: .groceries)
        let carries = BudgetRollover.carries(budgets: [.groceries: 20_000], into: december, calendar: calendar) { start, end in
            transactions.filter { $0.timestamp >= start && $0.timestamp < end }
        }
        XCTAssertEqual(carries, [.groceries: 5_000])
    }

    func testDailyAllowanceUsesTheRolledOverLimit() {
        let december = SpendingInsights.month(containing: date(12, 1), calendar: calendar)
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9))!
        // 10 days left (22nd to 31st). £100 budget + £50 rolled over, £50 spent before today.
        let allowance = BudgetCalculator.dailyAllowance(budgets: [.groceries: 10_000], transactions: [tx("1", 5_000, date(12, 3))],
                                                        month: december, now: now, calendar: calendar, rollover: [.groceries: 5_000])
        XCTAssertEqual(allowance?.allowanceMinor, 1_000)
        let without = BudgetCalculator.dailyAllowance(budgets: [.groceries: 10_000], transactions: [tx("1", 5_000, date(12, 3))],
                                                      month: december, now: now, calendar: calendar)
        XCTAssertEqual(without?.allowanceMinor, 500)
    }

    func testStreakJudgesDaysAgainstTheRolledOverAllowance() {
        // November: £155 of a £310 budget, so December starts with £155 more (£465 over 31 days).
        let transactions = [tx("nov", 15_500, date(11, 10)), tx("dec", 1_200, date(12, 1))]
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 20))!
        let rolled = BudgetCalculator.underBudgetStreak(transactions, budgets: [.groceries: 31_000], now: now,
                                                        calendar: calendar, rollover: [.groceries])
        XCTAssertEqual(rolled?.todayAllowanceMinor, 1_500, "The same allowance Today shows")
        XCTAssertEqual(rolled?.isTodaySafe, true)
        let plain = BudgetCalculator.underBudgetStreak(transactions, budgets: [.groceries: 31_000], now: now, calendar: calendar)
        XCTAssertEqual(plain?.todayAllowanceMinor, 1_000)
        XCTAssertEqual(plain?.isTodaySafe, false)
    }

    // MARK: The switch

    func testSwitchIsOffByDefaultAndKeptInDefaults() {
        let suite = "BudgetRolloverTests.switch"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        BudgetRollover.register(defaults: defaults)
        XCTAssertFalse(BudgetRollover.isEnabled(for: .groceries))
        BudgetRollover.setEnabled(true, for: .groceries)
        BudgetRollover.setEnabled(true, for: .coffee)
        BudgetRollover.setEnabled(false, for: .coffee)
        XCTAssertEqual(BudgetRollover.enabledCategories, [.groceries])
        XCTAssertEqual(defaults.stringArray(forKey: BudgetRollover.storageKey), [SpendCategory.groceries.rawValue])
        // "Delete all my data" empties the defaults.
        defaults.removeObject(forKey: BudgetRollover.storageKey)
        XCTAssertTrue(BudgetRollover.enabledCategories.isEmpty)
    }

    func testUnknownStoredCategoriesAreDropped() {
        XCTAssertEqual(BudgetRollover.decode(["groceries", "not-a-category"]), [.groceries])
        XCTAssertEqual(BudgetRollover.encode([.groceries, .coffee]), ["coffee", "groceries"])
    }
}
