import Foundation
@testable import SharedModels
import XCTest

final class WidgetAmountsTests: XCTestCase {
    func testHiddenAmountsAreMasked() {
        XCTAssertEqual(WidgetAmounts.money(minorUnits: 1_234, currencyCode: "GBP", hidden: true), "••••")
        XCTAssertEqual(WidgetAmounts.money(minorUnits: 1_234, currencyCode: "GBP", hidden: false),
                       MoneyFormatting.string(minorUnits: 1_234, currencyCode: "GBP"))
        XCTAssertEqual(WidgetAmounts.amount("£3.50", hidden: true), "••••")
        XCTAssertEqual(WidgetAmounts.amount("£3.50", hidden: false), "£3.50")
    }

    func testTheNextBillIsTheSoonestFromToday() {
        let now = Date(timeIntervalSince1970: 1_797_422_400)
        var snapshot = WidgetSnapshot.placeholder
        snapshot.upcoming = [
            .init(merchant: "Spotify", amountMinor: 1_199, date: now.addingTimeInterval(3 * 86_400)),
            .init(merchant: "Gone", amountMinor: 500, date: now.addingTimeInterval(-2 * 86_400)),
            .init(merchant: "Netflix", amountMinor: 1_099, date: now.addingTimeInterval(86_400)),
        ]
        XCTAssertEqual(snapshot.nextBill(at: now)?.merchant, "Netflix")
        snapshot.upcoming = nil
        XCTAssertNil(snapshot.nextBill(at: now))
    }
}
