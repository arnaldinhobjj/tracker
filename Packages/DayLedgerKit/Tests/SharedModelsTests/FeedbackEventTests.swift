@testable import SharedModels
import XCTest

final class FeedbackEventTests: XCTestCase {
    func testCategoryChangePlaysOnlyWhenTheChoiceChanges() {
        XCTAssertEqual(FeedbackEvent.categoryChange(from: nil, to: .groceries), .categoryChanged, "Picked a category")
        XCTAssertEqual(FeedbackEvent.categoryChange(from: .groceries, to: .eatingOut), .categoryChanged, "Picked another")
        XCTAssertEqual(FeedbackEvent.categoryChange(from: .groceries, to: nil), .categoryChanged, "Back to automatic")
        XCTAssertNil(FeedbackEvent.categoryChange(from: .groceries, to: .groceries))
        XCTAssertNil(FeedbackEvent.categoryChange(from: nil, to: nil))
    }

    func testMoneyAddedSaysWhenItReachesTheGoal() {
        let goal = SavingsGoal(name: "Holiday", targetMinor: 1_000, savedMinor: 400)
        XCTAssertEqual(FeedbackEvent.moneyAdded(before: goal, after: goal.adding(100)), .moneyAdded)
        XCTAssertEqual(FeedbackEvent.moneyAdded(before: goal, after: goal.adding(600)), .goalReached, "Exactly the target")
        XCTAssertEqual(FeedbackEvent.moneyAdded(before: goal, after: goal.adding(900)), .goalReached, "More than the target")

        let reached = SavingsGoal(name: "Done", targetMinor: 1_000, savedMinor: 1_000)
        XCTAssertEqual(FeedbackEvent.moneyAdded(before: reached, after: reached.adding(50)), .moneyAdded,
                       "Already reached: no second celebration")
        XCTAssertNil(FeedbackEvent.moneyAdded(before: goal, after: goal), "Nothing added")
    }

    func testBudgetsSavedIsSilentWhenAllAreCleared() {
        XCTAssertEqual(FeedbackEvent.budgetsSaved([.groceries: 30_000]), .budgetSaved)
        XCTAssertNil(FeedbackEvent.budgetsSaved([:]))
    }

    func testThrottleKeepsABurstToOneTapOfEachKind() {
        var throttle = FeedbackThrottle(interval: 0.4)
        let start = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(throttle.shouldPlay(.categoryChanged, at: start))
        XCTAssertFalse(throttle.shouldPlay(.categoryChanged, at: start), "Same moment: many rows changed together")
        XCTAssertFalse(throttle.shouldPlay(.categoryChanged, at: start.addingTimeInterval(0.3)))
        XCTAssertTrue(throttle.shouldPlay(.moneyAdded, at: start.addingTimeInterval(0.1)), "Another kind isn't held back")
        XCTAssertTrue(throttle.shouldPlay(.categoryChanged, at: start.addingTimeInterval(0.5)))
        XCTAssertTrue(throttle.shouldPlay(.categoryChanged, at: start.addingTimeInterval(-60)),
                      "A clock that went back doesn't silence it")
    }
}
