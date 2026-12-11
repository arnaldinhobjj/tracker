@testable import SharedModels
import XCTest

final class SpendingTalliesTests: XCTestCase {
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

    func testLargePurchases() {
        let transactions = [tx("IKEA", 12_500, date(4, 1)), tx("Currys", 10_000, date(4, 2)), tx("Tesco", 9_999, date(4, 3)),
                            tx("Refund", 20_000, date(4, 4), direction: .credit), tx("Rent share", 50_000, date(4, 5), excluded: true),
                            tx("To savings", 30_000, date(4, 6), .transfer)]
        XCTAssertEqual(SpendingInsights.largePurchases(transactions, atLeast: 10_000), LargePurchases(count: 2, totalMinor: 22_500),
                       "At or over £100; refunds, excluded payments and transfers left out")
        XCTAssertEqual(SpendingInsights.largePurchases(transactions, atLeast: 20_000).count, 0)
    }

    func testBiggestPurchasesCSV() {
        let transactions = [tx("Pret", 450, date(4, 2), .coffee), tx("IKEA", 12_500, date(4, 1), .home),
                            tx("Tesco", 2_000, date(4, 3), .groceries), tx("Refund", 50_000, date(4, 4), direction: .credit)]
        XCTAssertEqual(CSVExport.biggestPurchases(transactions, limit: 2, timeZone: calendar.timeZone), """
        Date,Merchant,Category,Amount,Currency\r
        2024-04-01,IKEA,\(SpendCategory.home.displayName),125.00,GBP\r
        2024-04-03,Tesco,\(SpendCategory.groceries.displayName),20.00,GBP\r

        """)
    }
}
