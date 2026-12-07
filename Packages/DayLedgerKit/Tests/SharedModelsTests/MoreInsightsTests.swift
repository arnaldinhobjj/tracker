@testable import SharedModels
import XCTest

final class MoreInsightsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12, year: Int = 2024) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, bankCategory: String = "PURCHASE",
                    pending: Bool = false, excluded: Bool = false, id: String = UUID().uuidString) -> BankTransaction {
        BankTransaction(id: id, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: bankCategory, category: category, timestamp: at, hasTime: true,
                        isPending: pending, isExcludedFromSpending: excluded)
    }

    func testTopMerchantsJoinSpellingsAndTakeOffRefunds() {
        let transactions = [
            tx("NETFLIX.COM", 1_099, date(3, 1)),
            tx("Netflix", 1_099, date(3, 20)),
            tx("Tesco", 5_000, date(3, 2)),
            tx("Tesco", 1_000, date(3, 3), direction: .credit),                 // A refund.
            tx("Boots", 2_000, date(3, 4)),
            tx("Boots", 2_000, date(3, 5), direction: .credit),                 // Fully refunded.
            tx("Savings", 90_000, date(3, 6), .transfer, bankCategory: "TRANSFER"),
            tx("Pret", 99_999, date(3, 7), excluded: true),
        ]
        let top = SpendingInsights.topMerchants(transactions)
        XCTAssertEqual(top.map(\.merchant), ["Tesco", "Netflix"], "Named as most recently; Boots nets to nothing")
        XCTAssertEqual(top.map(\.amountMinor), [4_000, 2_198])
        XCTAssertEqual(top.map(\.paymentCount), [1, 2])
        XCTAssertEqual(SpendingInsights.topMerchants(transactions, limit: 1).count, 1)
    }

    func testBiggestPurchasesAreSpendingOnly() {
        let transactions = [
            tx("Small", 500, date(3, 1)),
            tx("TV", 49_900, date(3, 2)),
            tx("Salary", 250_000, date(3, 3), .income, direction: .credit, bankCategory: "CREDIT"),
            tx("Flight", 49_900, date(3, 4)),
            tx("Work laptop", 99_900, date(3, 5), excluded: true),
        ]
        XCTAssertEqual(SpendingInsights.biggestPurchases(transactions, limit: 2).map(\.merchant), ["Flight", "TV"],
                       "Same amount: newest first")
        XCTAssertEqual(SpendingInsights.biggestPurchases(transactions).count, 3)
    }

    func testWeekdayAveragesStartMondayAndOnlyCountKnownDays() {
        // Monday 4 March 2024. Two weeks before it: 19 Feb to 3 Mar.
        let weekStart = date(3, 4, 0)
        let transactions = [
            tx("A", 1_000, date(2, 19)),   // Monday
            tx("B", 3_000, date(2, 26)),   // Monday
            tx("C", 700, date(3, 2)),      // Saturday
            tx("D", 9_999, date(3, 4)),    // This week: not counted.
            tx("E", 9_999, date(2, 18)),   // Too early.
        ]
        let averages = SpendingInsights.weekdayAverages(transactions, weeks: 2, before: weekStart, since: date(2, 1),
                                                        calendar: calendar)
        XCTAssertEqual(averages.map(\.weekday), [2, 3, 4, 5, 6, 7, 1], "Monday first")
        XCTAssertEqual(averages.first?.averageMinor, 2_000)
        XCTAssertEqual(averages[5].averageMinor, 350, "Saturday: £7 over two Saturdays")

        // DayLedger only has history from Saturday 2 March: one Saturday, one Sunday.
        let short = SpendingInsights.weekdayAverages(transactions, weeks: 2, before: weekStart, since: date(3, 2, 9),
                                                     calendar: calendar)
        XCTAssertEqual(short.map(\.weekday), [7, 1])
        XCTAssertEqual(short.first?.averageMinor, 700)
        XCTAssertTrue(SpendingInsights.weekdayAverages(transactions, weeks: 2, before: weekStart, since: nil, calendar: calendar).isEmpty)
    }

    func testMoneyInAndOut() {
        let transactions = [
            tx("Employer", 200_000, date(3, 1), .income, direction: .credit, bankCategory: "CREDIT"),
            tx("Tesco", 5_000, date(3, 2), .groceries),
            tx("Tesco", 1_000, date(3, 3), .groceries, direction: .credit),   // A refund, not income.
            tx("Me", 50_000, date(3, 4), .transfer, direction: .credit, bankCategory: "TRANSFER"),
        ]
        let money = SpendingInsights.moneyInAndOut(transactions)
        XCTAssertEqual(money.inMinor, 200_000)
        XCTAssertEqual(money.outMinor, 4_000)
        XCTAssertEqual(money.differenceMinor, 196_000)
    }

    func testYearSoFarAgainstTheSameStretchLastYear() {
        let now = date(3, 10, 12, year: 2025)
        let thisYear = [tx("A", 1_000, date(1, 5, year: 2025), .groceries), tx("B", 2_500, date(3, 9, year: 2025), .coffee),
                        tx("Old", 9_999, date(12, 31, year: 2024))]
        let lastYear = [tx("C", 4_000, date(2, 1, year: 2024)), tx("Later", 9_999, date(6, 1, year: 2024))]
        let year = SpendingInsights.yearSoFar(thisYear: thisYear, lastYear: lastYear, hasDataFromLastYear: true,
                                              now: now, calendar: calendar)
        XCTAssertEqual(year.year, 2025)
        XCTAssertEqual(year.totalMinor, 3_500)
        XCTAssertEqual(year.byCategory.map(\.category), [.coffee, .groceries])
        XCTAssertEqual(year.lastYearSameStretchMinor, 4_000, "1 January to 10 March 2024 only")
        XCTAssertNil(SpendingInsights.yearSoFar(thisYear: thisYear, lastYear: [], hasDataFromLastYear: false, now: now,
                                                calendar: calendar).lastYearSameStretchMinor)
    }

    func testBudgetPace() {
        let april = SpendingInsights.month(containing: date(4, 15), calendar: calendar)   // 30 days.
        let halfway = april.start.addingTimeInterval(april.duration / 2)
        func pace(_ spent: Int) -> Int? {
            BudgetCalculator.paceDifferenceMinor(BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: spent),
                                                 month: april, now: halfway)
        }
        XCTAssertEqual(pace(15_000), 5_000, "Ahead of pace")
        XCTAssertEqual(pace(6_000), -4_000, "Under pace")
        XCTAssertNil(pace(10_050), "Within £1")
        XCTAssertNil(pace(25_000), "Already over: the budget row says so")
        XCTAssertNil(BudgetCalculator.paceDifferenceMinor(BudgetStatus(category: .groceries, limitMinor: 20_000, spentMinor: 1),
                                                          month: april, now: date(5, 2)), "Not this month")
    }

    func testPossibleDuplicateCharges() {
        let first = tx("AMAZON.CO.UK", 2_999, date(3, 1, 10), id: "1")
        let candidates = [
            first,
            tx("Amazon", 2_999, date(3, 1, 22), id: "2"),
            tx("Amazon", 2_999, date(3, 3, 10), id: "late"),
            tx("Amazon", 3_000, date(3, 1, 11), id: "other amount"),
            tx("Amazon", 2_999, date(3, 1, 12), pending: true, id: "pending"),
            tx("Amazon", 2_999, date(3, 1, 13), direction: .credit, id: "refund"),
        ]
        XCTAssertEqual(DuplicateChargeDetector.possibleDuplicates(of: first, among: candidates).map(\.id), ["2"])
        XCTAssertTrue(DuplicateChargeDetector.possibleDuplicates(of: candidates[4], among: candidates).isEmpty,
                      "A pending payment can still change")
    }

    func testNewRegularPaymentsAndPendingTotal() {
        var payment = RecurringPayment(merchant: "Gym", category: .health, cadence: .monthly, amountMinor: 3_000, occurrences: 2,
                                       lastPaid: date(3, 1), nextExpected: date(4, 1), firstPaid: date(2, 1))
        XCTAssertTrue(payment.isNew(now: date(3, 10)))
        XCTAssertFalse(payment.isNew(now: date(3, 20)))
        payment.firstPaid = nil
        XCTAssertFalse(payment.isNew(now: date(3, 10)))

        let detected = RecurringPaymentDetector.detect(in: [tx("Gym", 3_000, date(1, 1)), tx("Gym", 3_000, date(2, 1))],
                                                       now: date(2, 10), calendar: calendar)
        XCTAssertEqual(detected.first?.firstPaid, date(1, 1))

        let today = [tx("Pret", 500, date(3, 1), pending: true), tx("Tesco", 1_200, date(3, 1)),
                     tx("Pret", 100, date(3, 1), direction: .credit, pending: true)]
        XCTAssertEqual(SpendingCalculator.pendingSpendMinor(today), 400)
    }
}
