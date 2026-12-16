import Foundation
import XCTest
@testable import SharedModels

final class WalletPassTests: XCTestCase {
    func testChoiceRoundTrips() {
        XCTAssertEqual(WalletPassChoice(rawValue: "budget"), .budget)
        XCTAssertEqual(WalletPassChoice(rawValue: WalletPassChoice.goal(id: "abc").rawValue), .goal(id: "abc"))
        XCTAssertNil(WalletPassChoice(rawValue: "goal:"))
        XCTAssertNil(WalletPassChoice(rawValue: "other"))
    }

    func testBudgetPercentAddsUpEveryBudget() {
        let statuses = [
            BudgetStatus(category: .groceries, limitMinor: 30_000, spentMinor: 15_000),
            BudgetStatus(category: .eatingOut, limitMinor: 10_000, spentMinor: 14_000, rolledOverMinor: 2_000),
        ]
        XCTAssertEqual(WalletPassContent.budget(statuses), WalletPassContent(kind: .budget, percent: 73))
        XCTAssertNil(WalletPassContent.budget([]))
        XCTAssertNil(WalletPassContent.budget([BudgetStatus(category: .groceries, limitMinor: 0, spentMinor: 500)]))
        let wayOver = [BudgetStatus(category: .groceries, limitMinor: 100, spentMinor: 50_000)]
        XCTAssertEqual(WalletPassContent.budget(wayOver)?.percent, WalletPassContent.maxBudgetPercent)
    }

    func testGoalPercentRoundsDownAndStopsAt100() {
        XCTAssertEqual(WalletPassContent.goal(SavingsGoal(name: "Trip", targetMinor: 30_000, savedMinor: 29_999))?.percent, 99)
        XCTAssertEqual(WalletPassContent.goal(SavingsGoal(name: "Trip", targetMinor: 30_000, savedMinor: 40_000))?.percent, 100)
        XCTAssertEqual(WalletPassContent.goal(SavingsGoal(name: "Trip", targetMinor: 30_000, savedMinor: -5))?.percent, 0)
        XCTAssertNil(WalletPassContent.goal(SavingsGoal(name: "Trip", targetMinor: 0)))
    }

    func testTheBodyHoldsNoAmountOrName() throws {
        let body = try XCTUnwrap(String(data: WalletPassContent(kind: .goal, percent: 40).body(), encoding: .utf8))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
        XCTAssertEqual(Set(object.keys), ["kind", "percent"])
        XCTAssertEqual(object["kind"] as? String, "goal")
        XCTAssertEqual((object["percent"] as? NSNumber)?.intValue, 40)
    }
}
