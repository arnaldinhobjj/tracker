@testable import SharedModels
import XCTest

final class SpendingStreaksTests: XCTestCase {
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

    /// April has 30 days: £300 of budgets is £10 a day to start with.
    private let budgets: [SpendCategory: Int] = [.groceries: 30_000]

    private func streak(_ transactions: [BankTransaction], now: Date,
                        budgets: [SpendCategory: Int]? = nil) -> UnderBudgetStreak? {
        BudgetCalculator.underBudgetStreak(transactions, budgets: budgets ?? self.budgets, now: now, calendar: calendar)
    }

    func testNilWithoutBudgetsOrTransactions() {
        XCTAssertNil(streak([tx(500, date(4, 1))], now: date(4, 3), budgets: [:]))
        XCTAssertNil(streak([tx(500, date(4, 1))], now: date(4, 3), budgets: [.groceries: 0, .transfer: 10_000]),
                     "Only positive budgets for spending categories count")
        XCTAssertNil(streak([], now: date(4, 3)))
        XCTAssertNil(streak([tx(500, date(4, 5))], now: date(4, 3)), "Nothing up to now")
    }

    func testCountsFinishedDaysWithinTheAllowance() {
        // 1st: £5 of £10. 2nd: nothing. 3rd: £8. Today is the 4th with nothing spent yet.
        let result = streak([tx(500, date(4, 1)), tx(800, date(4, 3))], now: date(4, 4))
        XCTAssertEqual(result?.currentDays, 3)
        XCTAssertEqual(result?.bestDays, 3)
        // £287 left over 27 days.
        XCTAssertEqual(result?.todayAllowanceMinor, 28_700 / 27)
        XCTAssertEqual(result?.todaySpentMinor, 0)
        XCTAssertEqual(result?.isTodaySafe, true)
        XCTAssertEqual(result?.todayLeftMinor, 28_700 / 27)
        XCTAssertEqual(result?.daysIfTodayHolds, 4)
    }

    func testFirstDayIsTodayHasNoFinishedDays() {
        let result = streak([tx(400, date(4, 10, 9))], now: date(4, 10))
        XCTAssertEqual(result?.currentDays, 0)
        XCTAssertEqual(result?.bestDays, 0)
        // The full £300 over the 21 days from the 10th.
        XCTAssertEqual(result?.todayAllowanceMinor, 30_000 / 21)
        XCTAssertEqual(result?.todaySpentMinor, 400)
        XCTAssertEqual(result?.daysIfTodayHolds, 1)
    }

    func testDayOverTheAllowanceBreaksTheRun() {
        // 1st and 2nd under, 3rd over (£50), 4th under; today is the 5th.
        let transactions = [tx(500, date(4, 1)), tx(500, date(4, 2)), tx(5_000, date(4, 3)), tx(100, date(4, 4))]
        let result = streak(transactions, now: date(4, 5))
        XCTAssertEqual(result?.currentDays, 1)
        XCTAssertEqual(result?.bestDays, 2)
    }

    func testSpendingExactlyTheAllowanceIsWithinIt() {
        let result = streak([tx(1_000, date(4, 1))], now: date(4, 2))
        XCTAssertEqual(result?.currentDays, 1)
        let over = streak([tx(1_001, date(4, 1))], now: date(4, 2))
        XCTAssertEqual(over?.currentDays, 0)
    }

    func testTodayOverEndsTheRunButKeepsTheBest() {
        let transactions = [tx(500, date(4, 1)), tx(500, date(4, 2)), tx(9_000, date(4, 3, 9))]
        let result = streak(transactions, now: date(4, 3))
        XCTAssertEqual(result?.currentDays, 0)
        XCTAssertEqual(result?.bestDays, 2)
        XCTAssertEqual(result?.isTodaySafe, false)
        XCTAssertEqual(result?.todayLeftMinor, 0)
        XCTAssertEqual(result?.daysIfTodayHolds, 0)
    }

    func testTransactionsLaterThanNowDoNotCount() {
        let transactions = [tx(500, date(4, 1)), tx(9_000, date(4, 2, 18))]
        XCTAssertEqual(streak(transactions, now: date(4, 2, 12))?.isTodaySafe, true)
        XCTAssertEqual(streak(transactions, now: date(4, 2, 19))?.isTodaySafe, false)
    }

    func testOnlyBudgetedSpendingCounts() {
        let transactions = [tx(100, date(4, 1)),
                            tx(50_000, date(4, 2), .shopping),                    // no budget
                            tx(50_000, date(4, 2), .transfer),
                            tx(50_000, date(4, 2), excluded: true),
                            tx(50_000, date(4, 2), .income, direction: .credit)]
        let result = streak(transactions, now: date(4, 3))
        XCTAssertEqual(result?.currentDays, 2)
        XCTAssertEqual(result?.todayAllowanceMinor, 29_900 / 28)
    }

    func testRefundReducesItsDayAndRaisesLaterAllowances() {
        // £50 spent and £45 refunded on the 2nd: £5 net, within the allowance.
        let transactions = [tx(100, date(4, 1)), tx(5_000, date(4, 2, 9)), tx(4_500, date(4, 2, 15), direction: .credit)]
        let result = streak(transactions, now: date(4, 3))
        XCTAssertEqual(result?.currentDays, 2)
        XCTAssertEqual(result?.todayAllowanceMinor, (30_000 - 600) / 28)
    }

    func testCategoryInCreditIsNotMoneyForTheOthers() {
        let both: [SpendCategory: Int] = [.groceries: 15_000, .eatingOut: 15_000]
        // A £100 eating-out refund on the 1st doesn't cover £20 of groceries on the 2nd.
        let transactions = [tx(10_000, date(4, 1), .eatingOut, direction: .credit), tx(2_000, date(4, 2))]
        let result = streak(transactions, now: date(4, 3), budgets: both)
        XCTAssertEqual(result?.currentDays, 0, "£20 is over the 2nd's allowance of £300 / 29")
        XCTAssertEqual(result?.bestDays, 1)
        XCTAssertEqual(result?.todayAllowanceMinor, 28_000 / 28)
    }

    func testBudgetsUsedUpLeaveNoAllowance() {
        // £350 on the 1st uses up everything: later days are only within the allowance of zero
        // when nothing is spent.
        let transactions = [tx(35_000, date(4, 1)), tx(100, date(4, 4))]
        let result = streak(transactions, now: date(4, 6))
        XCTAssertEqual(result?.bestDays, 2, "The 2nd and 3rd")
        XCTAssertEqual(result?.currentDays, 1, "The 5th")
        XCTAssertEqual(result?.todayAllowanceMinor, 0)
        XCTAssertEqual(result?.isTodaySafe, true)
        XCTAssertEqual(result?.todayLeftMinor, 0)
    }

    func testRunCarriesAcrossMonthsAndTheAllowanceStartsAgain() {
        // 29 and 30 April under; £290 on the 30th would be over, so keep April light.
        let transactions = [tx(100, date(4, 29)), tx(100, date(4, 30)), tx(900, date(5, 1))]
        let result = streak(transactions, now: date(5, 2))
        XCTAssertEqual(result?.currentDays, 3)
        XCTAssertEqual(result?.bestDays, 3)
        // May: £300 less the £9 of the 1st, over the 30 days from the 2nd.
        XCTAssertEqual(result?.todayAllowanceMinor, (30_000 - 900) / 30)
    }

    func testLastDayOfTheMonthCanUseAllThatIsLeft() {
        let transactions = [tx(100, date(4, 29)), tx(29_900, date(4, 30))]
        XCTAssertEqual(streak(transactions, now: date(5, 1))?.currentDays, 2)
        let over = [tx(100, date(4, 29)), tx(29_901, date(4, 30))]
        XCTAssertEqual(streak(over, now: date(5, 1))?.currentDays, 0)
    }

    func testDaysAcrossTheClockChangeAreCountedOnce() {
        // Clocks go forward on 31 March 2024 in London.
        let transactions = [tx(100, date(3, 29)), tx(100, date(4, 2))]
        XCTAssertEqual(streak(transactions, now: date(4, 3))?.currentDays, 5)
    }
}
