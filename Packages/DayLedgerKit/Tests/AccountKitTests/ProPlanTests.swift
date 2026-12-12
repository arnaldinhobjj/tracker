import XCTest
@testable import AccountKit

final class ProPlanTests: XCTestCase {
    func testProductIDsRoundTrip() {
        XCTAssertEqual(ProPlan.monthly.productID, "app.dayledger.pro.monthly")
        XCTAssertEqual(ProPlan.yearly.productID, "app.dayledger.pro.yearly")
        XCTAssertEqual(ProPlan.allProductIDs, ["app.dayledger.pro.monthly", "app.dayledger.pro.yearly"])
        XCTAssertEqual(ProPlan(productID: "app.dayledger.pro.monthly"), .monthly)
        XCTAssertEqual(ProPlan(productID: "app.dayledger.pro.yearly"), .yearly)
        XCTAssertNil(ProPlan(productID: "app.dayledger.pro.lifetime"))
        XCTAssertNil(ProPlan(productID: ""))
    }

    func testYearlyIsPreferredWhenAvailable() {
        XCTAssertEqual(ProPlan.preferred(among: [.monthly, .yearly]), .yearly)
        XCTAssertEqual(ProPlan.preferred(among: [.yearly]), .yearly)
        XCTAssertEqual(ProPlan.preferred(among: [.monthly]), .monthly, "Only the monthly plan loaded")
        XCTAssertNil(ProPlan.preferred(among: [ProPlan]()))
    }

    func testSavingAtTheLaunchPrices() {
        let monthly = Decimal(string: "4.99")!
        let yearly = Decimal(string: "39.99")!
        XCTAssertEqual(ProPlan.yearOfMonthlyPayments(monthlyPrice: monthly), Decimal(string: "59.88"))
        // (59.88 - 39.99) / 59.88 = 33.2%
        XCTAssertEqual(ProPlan.yearlySavingPercent(monthlyPrice: monthly, yearlyPrice: yearly), 33)
        let perMonth = NSDecimalNumber(decimal: ProPlan.monthlyEquivalent(yearlyPrice: yearly)).doubleValue
        XCTAssertEqual(perMonth, 3.3325, accuracy: 0.0001)
    }

    func testSavingIsRoundedDown() {
        // 12 × 10 = 120; 80.01 saves 33.325% and 60.01 saves 49.99%: neither is rounded up.
        XCTAssertEqual(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: Decimal(string: "80.01")!), 33)
        XCTAssertEqual(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: Decimal(string: "60.01")!), 49)
        XCTAssertEqual(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: 60), 50)
    }

    func testNoSavingIsShownWhenYearlyIsNotCheaper() {
        XCTAssertNil(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: 120), "Same as twelve months")
        XCTAssertNil(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: 130), "Dearer than twelve months")
        XCTAssertNil(ProPlan.yearlySavingPercent(monthlyPrice: 10, yearlyPrice: Decimal(string: "119.50")!), "Under 1%")
        XCTAssertNil(ProPlan.yearlySavingPercent(monthlyPrice: 0, yearlyPrice: 40))
        XCTAssertNil(ProPlan.yearlySavingPercent(monthlyPrice: 5, yearlyPrice: 0))
    }
}
