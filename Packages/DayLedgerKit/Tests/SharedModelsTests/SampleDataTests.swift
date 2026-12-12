@testable import SharedModels
import XCTest

final class SampleDataTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 15, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testEveryTransactionIsMarkedAsSample() {
        let transactions = SampleData.transactions(asOf: date(2024, 6, 12), calendar: calendar)
        XCTAssertGreaterThan(transactions.count, 150)
        XCTAssertTrue(transactions.allSatisfy(SampleData.isSample))
        XCTAssertTrue(transactions.allSatisfy { $0.id.hasPrefix("sample-current:") })
        XCTAssertTrue(transactions.allSatisfy { $0.rawDescription.hasPrefix("SAMPLE DATA ") })
        XCTAssertEqual(Set(transactions.map(\.id)).count, transactions.count, "Ids are unique")
    }

    func testExportedRowsSaySampleData() {
        let transactions = SampleData.transactions(asOf: date(2024, 6, 12), days: 7, calendar: calendar)
        let rows = CSVExport.transactions(transactions, timeZone: calendar.timeZone).components(separatedBy: "\r\n").dropFirst().filter { !$0.isEmpty }
        XCTAssertEqual(rows.count, transactions.count)
        XCTAssertTrue(rows.allSatisfy { $0.contains("SAMPLE DATA ") && $0.contains("sample-current") })
    }

    func testRealTransactionIsNotSample() {
        let real = BankTransaction(id: "acc:1", accountID: "acc", merchant: "Tesco", rawDescription: "TESCO", amountMinor: 100,
                                   direction: .debit, bankCategory: "PURCHASE", category: .groceries, timestamp: date(2024, 6, 12),
                                   hasTime: true, isPending: false)
        XCTAssertFalse(SampleData.isSample(real))
    }

    func testSameDayGivesSameTransactions() {
        XCTAssertEqual(SampleData.transactions(asOf: date(2024, 6, 12), calendar: calendar),
                       SampleData.transactions(asOf: date(2024, 6, 12), calendar: calendar))
    }

    func testEarlierDaysKeepTheirTransactionsTheNextDay() {
        let wednesday = SampleData.transactions(asOf: date(2024, 6, 12, 23, 59), calendar: calendar)
        let thursday = SampleData.transactions(asOf: date(2024, 6, 13, 23, 59), calendar: calendar)
        let cutoff = date(2024, 6, 12, 0)
        // Thursday's history starts a day later, so leave out Wednesday's oldest day.
        let before = wednesday.filter { $0.timestamp < cutoff && $0.timestamp >= date(2024, 2, 15, 0) }
        let stillThere = Dictionary(uniqueKeysWithValues: thursday.map { ($0.id, $0) })
        XCTAssertFalse(before.isEmpty)
        for transaction in before {
            XCTAssertEqual(stillThere[transaction.id], transaction)
        }
    }

    func testNothingIsDatedAfterNowAndHistoryGoesBackMonths() {
        for now in [date(2024, 6, 12, 0, 1), date(2024, 6, 12, 9, 20), date(2024, 6, 15, 23, 0), date(2024, 3, 31, 1, 30)] {
            let transactions = SampleData.transactions(asOf: now, calendar: calendar)
            XCTAssertTrue(transactions.allSatisfy { $0.timestamp <= now })
            let oldest = transactions.map(\.timestamp).min()!
            XCTAssertGreaterThan(now.timeIntervalSince(oldest), 100 * 86_400)
            XCTAssertEqual(transactions, transactions.sorted { $0.timestamp > $1.timestamp || ($0.timestamp == $1.timestamp && $0.id < $1.id) },
                           "Newest first")
        }
    }

    func testTodayIsFilledInWhateverTheDayOrTime() {
        // A Sunday just after midnight, a weekday morning and a Saturday night.
        for now in [date(2024, 6, 9, 0, 5), date(2024, 6, 12, 8, 0), date(2024, 6, 15, 22, 0)] {
            let today = SpendingCalculator.transactions(SampleData.transactions(asOf: now, calendar: calendar), on: now, calendar: calendar)
            XCTAssertGreaterThanOrEqual(today.filter(SpendingCalculator.isSpend).count, 4)
            XCTAssertGreaterThan(SpendingCalculator.netSpendMinor(today), 500)
            XCTAssertEqual(today.filter(\.isPending).count, 1, "The latest card payment is still pending")
        }
        let earlier = SampleData.transactions(asOf: date(2024, 6, 12), calendar: calendar).filter { $0.timestamp < date(2024, 6, 12, 0) }
        XCTAssertFalse(earlier.contains(where: \.isPending))
    }

    func testRegularPaymentsAreDetected() {
        let now = date(2024, 6, 12)
        let recurring = RecurringPaymentDetector.detect(in: SampleData.transactions(asOf: now, calendar: calendar), now: now, calendar: calendar)
        let monthly = Set(recurring.filter { $0.cadence == .monthly }.map(\.merchant))
        for merchant in ["Netflix", "Spotify", "PureGym", "EE Mobile", "Oakfield Lettings"] {
            XCTAssertTrue(monthly.contains(merchant), "\(merchant) should be a monthly payment, found \(monthly)")
        }
    }

    func testIncomeCoversSpendingAndThereAreRefunds() {
        let now = date(2024, 6, 12)
        let transactions = SampleData.transactions(asOf: now, calendar: calendar)
        let may = transactions.filter { $0.timestamp >= date(2024, 5, 1, 0) && $0.timestamp < date(2024, 6, 1, 0) }
        let income = may.filter { $0.category == .income }.reduce(0) { $0 + $1.amountMinor }
        let spent = SpendingCalculator.netSpendMinor(may)
        XCTAssertEqual(income, 265_000)
        XCTAssertGreaterThan(spent, 120_000)
        XCTAssertLessThan(spent, income)
        XCTAssertTrue(transactions.contains(where: SpendingCalculator.isRefund))
        XCTAssertGreaterThanOrEqual(Set(transactions.map(\.category)).count, 9)
    }

    func testBudgetsAreForCategoriesWithSpending() {
        let categories = Set(SampleData.transactions(asOf: date(2024, 6, 12), calendar: calendar).map(\.category))
        XCTAssertFalse(SampleData.budgets.isEmpty)
        XCTAssertTrue(SampleData.budgets.keys.allSatisfy(categories.contains))
        XCTAssertTrue(SampleData.budgets.values.allSatisfy { $0 > 0 })
    }
}
