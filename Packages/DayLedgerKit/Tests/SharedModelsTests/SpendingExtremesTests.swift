@testable import SharedModels
import XCTest

final class SpendingExtremesTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    private func date(_ month: Int, _ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2024, month: month, day: day, hour: hour))!
    }

    private func tx(_ merchant: String, _ pence: Int, _ at: Date, _ category: SpendCategory = .shopping,
                    direction: TransactionDirection = .debit, excluded: Bool = false) -> BankTransaction {
        BankTransaction(id: UUID().uuidString, accountID: "a", merchant: merchant, rawDescription: merchant, amountMinor: pence,
                        direction: direction, bankCategory: "PURCHASE", category: category, timestamp: at, hasTime: true,
                        isPending: false, isExcludedFromSpending: excluded)
    }

    func testSmallestPurchase() {
        let older = tx("Greggs", 150, date(4, 1))
        let newer = tx("Pret", 150, date(4, 2))
        let refund = tx("Boots", 50, date(4, 3), direction: .credit)
        let transactions = [older, newer, refund, tx("Tesco", 2_000, date(4, 2))]
        XCTAssertEqual(SpendingInsights.smallestPurchase(transactions)?.merchant, "Pret", "The newest on a tie; refunds aren't purchases")
        XCTAssertNil(SpendingInsights.smallestPurchase([older]), "Only one purchase")
        XCTAssertNil(SpendingInsights.smallestPurchase([older, newer]), "Every purchase the same")
    }

    func testTopCategoryShare() {
        let byCategory = [CategorySpend(category: .groceries, amountMinor: 3_000), CategorySpend(category: .coffee, amountMinor: 1_000)]
        XCTAssertEqual(SpendingInsights.topCategoryShare(byCategory, totalMinor: 4_000), TopCategoryShare(category: .groceries, percent: 75))
        XCTAssertNil(SpendingInsights.topCategoryShare(Array(byCategory.prefix(1)), totalMinor: 3_000), "One category is all of it")
        XCTAssertNil(SpendingInsights.topCategoryShare(byCategory, totalMinor: 0))
    }

    func testSubscriptions() {
        func payment(_ merchant: String, _ category: SpendCategory, _ cadence: RecurringPayment.Cadence, _ pence: Int) -> RecurringPayment {
            RecurringPayment(merchant: merchant, category: category, cadence: cadence, amountMinor: pence, occurrences: 3,
                             lastPaid: date(4, 1), nextExpected: date(5, 1))
        }
        let payments = [payment("Netflix", .subscriptions, .monthly, 1_099), payment("iCloud", .subscriptions, .yearly, 2_400),
                        payment("PureGym", .health, .monthly, 2_499)]
        XCTAssertEqual(RecurringPaymentDetector.subscriptions(payments), RegularPaymentGroup(count: 2, monthlyMinor: 1_299))
        XCTAssertNil(RecurringPaymentDetector.subscriptions(Array(payments.suffix(2))), "Only one subscription")
    }

    func testSmallPurchasesCSV() {
        let transactions = [tx("Pret", 450, date(4, 2), .coffee), tx("Tesco", 2_000, date(4, 1), .groceries),
                            tx("Greggs", 300, date(4, 1), .eatingOut), tx("Refund", 200, date(4, 3), direction: .credit),
                            tx("Shared", 100, date(4, 4), excluded: true), tx("Exactly", 500, date(4, 5))]
        XCTAssertEqual(CSVExport.smallPurchases(transactions, timeZone: calendar.timeZone), """
        Date,Description,Category,Amount,Currency\r
        2024-04-01,Greggs,\(SpendCategory.eatingOut.displayName),3.00,GBP\r
        2024-04-02,Pret,\(SpendCategory.coffee.displayName),4.50,GBP\r

        """)
    }
}
