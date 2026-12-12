@testable import SharedModels
import XCTest

final class DailyAllowanceTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ id: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .groceries,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE") -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: "M\(id)", rawDescription: "M", amountMinor: pence, direction: direction,
                        bankCategory: bankCategory, category: category, timestamp: at, hasTime: true, isPending: false)
    }

    private var june: DateInterval { SpendingInsights.month(containing: date(6, 15), calendar: calendar) }

    private func allowance(budgets: [SpendCategory: Int], _ transactions: [BankTransaction], now: Date) -> DailyAllowance? {
        BudgetCalculator.dailyAllowance(budgets: budgets, transactions: transactions, month: june, now: now, calendar: calendar)
    }

    func testNoBudgetsMeansNoAllowance() {
        XCTAssertNil(allowance(budgets: [:], [tx("1", 500, date(6, 21))], now: date(6, 21)))
        XCTAssertNil(allowance(budgets: [.groceries: 0], [], now: date(6, 21)), "A zero budget isn't a budget")
    }

    func testOutsideTheMonthMeansNoAllowance() {
        XCTAssertNil(allowance(budgets: [.groceries: 30_000], [], now: date(7, 1)))
        XCTAssertNil(allowance(budgets: [.groceries: 30_000], [], now: date(5, 31)))
    }

    func testAllowanceSharesWhatWasLeftThisMorningOverTheDaysLeft() throws {
        // £300 budget, £100 spent before the 21st: £200 over the 10 days from the 21st to the 30th.
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 30_000], [
            tx("1", 6_000, date(6, 3)), tx("2", 4_000, date(6, 20, 23)),
            tx("3", 500, date(6, 21, 9)),
        ], now: date(6, 21)))
        XCTAssertEqual(result.allowanceMinor, 2_000)
        XCTAssertEqual(result.spentTodayMinor, 500)
        XCTAssertEqual(result.leftMinor, 1_500)
        XCTAssertEqual(result.overMinor, 0)
        XCTAssertEqual(result.fraction, 0.25, accuracy: 0.0001)
        XCTAssertEqual(result.level, .onTrack)
    }

    func testSpendingTodayUsesTheAllowanceWithoutShrinkingIt() throws {
        let budgets: [SpendCategory: Int] = [.groceries: 30_000]
        let morning = try XCTUnwrap(allowance(budgets: budgets, [tx("1", 10_000, date(6, 3))], now: date(6, 21, 8)))
        let evening = try XCTUnwrap(allowance(budgets: budgets, [tx("1", 10_000, date(6, 3)), tx("2", 1_900, date(6, 21, 13))],
                                              now: date(6, 21, 20)))
        XCTAssertEqual(morning.allowanceMinor, evening.allowanceMinor)
        XCTAssertEqual(morning.leftMinor, 2_000)
        XCTAssertEqual(evening.leftMinor, 100)
        XCTAssertEqual(evening.level, .nearLimit)
    }

    func testFirstAndLastDayOfTheMonth() throws {
        let budgets: [SpendCategory: Int] = [.groceries: 30_000]
        XCTAssertEqual(try XCTUnwrap(allowance(budgets: budgets, [], now: date(6, 1, 0))).allowanceMinor, 1_000)
        // On the last day everything left is today's.
        let last = try XCTUnwrap(allowance(budgets: budgets, [tx("1", 25_000, date(6, 10))], now: date(6, 30, 23)))
        XCTAssertEqual(last.allowanceMinor, 5_000)
    }

    func testOnlyBudgetedCategoriesCount() throws {
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 30_000], [
            tx("1", 90_000, date(6, 2), .shopping),         // no budget: doesn't reduce the allowance
            tx("2", 700, date(6, 21, 9), .groceries),
            tx("3", 4_000, date(6, 21, 10), .shopping),     // no budget: not spent from the allowance
            tx("4", 50_000, date(6, 21, 11), .transfer),
        ], now: date(6, 21)))
        XCTAssertEqual(result.allowanceMinor, 3_000)
        XCTAssertEqual(result.spentTodayMinor, 700)
    }

    func testSeveralBudgetsAddUp() throws {
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 20_000, .coffee: 4_000], [
            tx("1", 3_000, date(6, 5), .groceries), tx("2", 1_000, date(6, 6), .coffee),
            tx("3", 300, date(6, 21, 8), .coffee), tx("4", 900, date(6, 21, 18), .groceries),
        ], now: date(6, 21, 19)))
        XCTAssertEqual(result.allowanceMinor, 2_000)   // (£240 − £40) ÷ 10
        XCTAssertEqual(result.spentTodayMinor, 1_200)
    }

    func testRefundsTodayNetWithinTheirCategoryButNeverBelowNothing() throws {
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 30_000, .coffee: 3_000], [
            tx("1", 1_000, date(6, 21, 9), .groceries),
            tx("2", 400, date(6, 21, 10), .groceries, direction: .credit),   // refund
            tx("3", 900, date(6, 21, 11), .coffee, direction: .credit),      // refund with nothing spent
        ], now: date(6, 21)))
        XCTAssertEqual(result.spentTodayMinor, 600)
    }

    func testOverTodaysAllowance() throws {
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 30_000], [
            tx("1", 10_000, date(6, 3)), tx("2", 2_750, date(6, 21, 9)),
        ], now: date(6, 21)))
        XCTAssertEqual(result.leftMinor, -750)
        XCTAssertEqual(result.overMinor, 750)
        XCTAssertEqual(result.fraction, 1)
        XCTAssertEqual(result.level, .over)
    }

    func testBudgetsAlreadyUsedUpLeaveNothingForToday() throws {
        let nothingSpent = try XCTUnwrap(allowance(budgets: [.groceries: 30_000], [tx("1", 35_000, date(6, 3))], now: date(6, 21)))
        XCTAssertEqual(nothingSpent.allowanceMinor, 0, "Never a negative allowance")
        XCTAssertEqual(nothingSpent.leftMinor, 0)
        XCTAssertEqual(nothingSpent.fraction, 1)
        XCTAssertEqual(nothingSpent.level, .over)

        let more = try XCTUnwrap(allowance(budgets: [.groceries: 30_000],
                                           [tx("1", 35_000, date(6, 3)), tx("2", 400, date(6, 21, 9))], now: date(6, 21)))
        XCTAssertEqual(more.overMinor, 400)
    }

    func testTransactionsOutsideTheMonthOrAfterTodayAreIgnored() throws {
        let result = try XCTUnwrap(allowance(budgets: [.groceries: 30_000], [
            tx("old", 20_000, date(5, 31)), tx("next", 20_000, date(7, 1)),
            tx("tomorrow", 5_000, date(6, 22, 1)),
        ], now: date(6, 21)))
        XCTAssertEqual(result.allowanceMinor, 3_000)
        XCTAssertEqual(result.spentTodayMinor, 0)
        XCTAssertEqual(result.level, .onTrack)
    }

    func testValuesAreNeverNegative() {
        let allowance = DailyAllowance(allowanceMinor: -5, spentTodayMinor: -9)
        XCTAssertEqual(allowance.allowanceMinor, 0)
        XCTAssertEqual(allowance.spentTodayMinor, 0)
    }
}
